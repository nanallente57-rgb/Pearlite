// 照片上的標註：點、線、框、圈、箭頭、文字、分界線、量長度（對照 Mac 版的 Marks.swift）
// 存在 options.marks：{t 種類, p 座標（原圖寬高的比例，平的 x,y…）, s 文字, c 顏色, a 箭頭, d 虛線, z 閉合, lw 粗細, sz 大小, r 框的比例, mag, k 錨點, e}
import { api, Btn, Check, clamp, clone, cx, drag, emit, g, h, IBtn, Icon, L, menuAt, NumField, Seg, Sel, Spin, T } from './lib.js';
import { choice, docsOf, opt, photoPath, photoPathOf, pickImage, S, saveSetting, say, setOption, setOptions, setting, docOf } from './core.js';
import { photoMag, pixelScale, refMM, scanFrom, segDist } from './photo.js';
import { parse, plain, RichField } from './rich.js';

export const COLORS = () => [['white', T('白'), '#fff'], ['black', T('黑'), '#000'], ['yellow', T('黃'), '#FFD400'], ['cyan', T('青'), '#3DDCFF'], ['magenta', T('洋紅'), '#FF4FD8'], ['red', T('紅'), '#FF3B30']];
export const LW = { thin: 0, normal: 1, bold: 2 }, SZ = { small: 0, normal: 1, large: 2 };
export const weights = () => [['thin', T('細')], ['normal', T('中')], ['bold', T('粗')]];
export const sizes = () => [['small', T('小')], ['normal', T('中')], ['large', T('大')]];
export const shortSizes = () => (L.lang === 'en' ? [['small', 'S'], ['normal', 'M'], ['large', 'L']] : sizes());
const at = (t, i) => t[clamp(i + 2, 0, t.length - 1)];
const lineF = i => at([0.35, 0.45, 0.6, 1, 1.5, 2, 2.6], i), sizeF = i => at([0.55, 0.65, 0.8, 1, 1.3, 1.6, 1.9], i), textF = i => at([0.68, 0.77, 0.86, 1, 1.21, 1.42, 1.64], i);
/** 單個標註相對全部差幾檔（舊的寫法 bold 這種＝相對 base） */
export const rel = (v, base, lv) => (!v ? 0 : v in lv ? lv[v] - (lv[base] ?? 1) : parseInt(v, 10) || 0);
export const relText = r => (r === 0 ? null : (r > 0 ? '+' : '') + r);
const TOOLS = () => [['select', 'cursor', T('選取'), T('選取')], ['point', 'plus', T('點（點掃描）'), T('點')], ['line', 'slash', T('線（線掃描）'), T('線')], ['box', 'box', T('框（面掃描、放大區域）'), T('框')], ['ellipse', 'oval', T('圈（特殊位置）'), T('圈')],
  ['arrow', 'arrow', T('箭頭（指物相、裂紋）'), T('箭頭')], ['text', 'text', T('文字'), T('文字')], ['trace', 'curve', T('分界線'), T('分界線')], ['measure', 'measure', T('量長度（層厚）'), T('量長度')]];
const HINT = { select: '點選標註後可移動、調整形狀，按 Delete 刪除', point: '點一下放一個 EDS 點，自動編號', line: '從起點拖到終點', box: '拖出一個框，可以指定比例或倍率', ellipse: '拖出一個圈', arrow: '從要指的地方拖到寫字的位置', text: '點一下放文字',
  trace: '點一下交界自動描線，不對的地方再點一下修正；Esc 完成', measure: '拖出要量的距離，長度自動標示' };
const short = t => (TOOLS().find(x => x[0] === t) || TOOLS()[0])[3];
const RATIOS = () => [['free', T('自由')], ['photo', T('同照片')], ['1:1', '1:1'], ['4:3', '4:3'], ['3:2', '3:2'], ['16:9', '16:9']];
/** 高÷寬；null＝自由 */
function ratio(id, m) {
  if (!id || id === 'free') return null;
  if (id === 'photo') { const c = m.content || [0, 0, m.w, m.scan_h || m.h]; return (c[3] - c[1]) / Math.max(1, c[2] - c[0]); }
  const p = id.split(':').map(Number);
  return p.length === 2 && p[0] > 0 ? p[1] / p[0] : null;
}

// ── 狀態 ──
export const mk = { marks: [], sel: null, tool: 'select', auto: null, draft: null, trace: [], fresh: null, busy: false, hint: () => T(HINT[mk.tool]) };
const f5 = v => Math.round(v * 1e5) / 1e5;
const pts = (m, x, key = 'p') => { const a = x[key] || [], o = []; for (let i = 0; i + 1 < a.length; i += 2) o.push({ x: a[i] * m.w, y: a[i + 1] * m.h }); return o; };
const flat = (m, q) => q.flatMap(p => [f5(p.x / m.w), f5(p.y / m.h)]);
const isAuto = x => x.t === 'trace' && !!(x.k && x.k.length);
const dashed = x => x.d ?? (x.t === 'ellipse' || x.t === 'trace');
const autoTrace = () => setting('markAutoTrace', true), boxRatio = () => setting('markBoxRatio', 'photo');
const rect = (a, b) => ({ x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(b.x - a.x), h: Math.abs(b.y - a.y) });
const setTool = t => { mk.tool = t; if (t !== 'trace') mk.auto = null; };

export function loadMarks() {
  const lw = opt('mark_lw') || 'normal', sz = opt('mark_size') || 'normal', a = clone(Array.isArray(opt('marks')) ? opt('marks').filter(x => x && x.p && x.p.length) : []);
  const s = opt('scanline');                     // 舊的「掃描線」：併進標註（一條線）
  if (Array.isArray(s) && s.length === 4 && !a.some(x => x.t === 'line')) a.push({ t: 'line', p: [...s], c: opt('scanline_color') || 'yellow', a: opt('scanline_arrow') === true });
  for (const x of a) {                           // 舊的單個標註（bold 這種）換成相對全部的檔數（全部變了跟著移）
    if (x.lw in LW) x.lw = relText(rel(x.lw, lw, LW));
    if (x.sz in SZ) x.sz = relText(rel(x.sz, sz, SZ));
  }
  Object.assign(mk, { marks: a, sel: null, tool: 'select', auto: null, draft: null, trace: [], fresh: null });
  if (S.selectedMark != null && a[S.selectedMark]) mk.sel = S.selectedMark;
  S.selectedMark = null;
  emit();
}
function save() {
  const kv = { marks: mk.marks.length ? mk.marks.map(x => Object.fromEntries(Object.entries(x).filter(e => e[1] != null))) : null };
  if (opt('scanline') != null) Object.assign(kv, { scanline: null, scanline_arrow: null });
  setOptions(kv);
}
function add(x) { mk.marks = [...mk.marks, x]; mk.sel = mk.fresh = mk.marks.length - 1; save(); }
function set(i, kv, quiet) { mk.marks = mk.marks.map((x, j) => (j === i ? { ...x, ...kv } : x)); quiet ? emit() : save(); }
function remove() { if (mk.sel == null) return; mk.marks = mk.marks.filter((_, j) => j !== mk.sel); mk.sel = null; save(); }
/** 取消選取：空的文字標註不要留 */
function deselect() {
  const x = mk.marks[mk.sel];
  if (x && x.t === 'text' && !(x.s || '').trim()) { mk.marks = mk.marks.filter(y => y !== x); mk.sel = null; save(); }
  mk.sel = null; emit();
}
export function closeMarks() { if (!mk.marks.length && !mk.trace.length) return; if (mk.trace.length >= 2 && mk.m) finishTrace(mk.m); mk.trace = []; deselect(); }
function finishTrace(m, closed) { if (mk.trace.length >= 2) add({ t: 'trace', p: flat(m, mk.trace), z: closed || null }); mk.trace = []; emit(); }

function hit(q, m, tol) {
  for (let i = mk.marks.length - 1; i >= 0; i--) {
    const x = mk.marks[i], p = pts(m, x);
    if (!p.length) continue;
    if (x.t === 'point') { if (Math.hypot(q.x - p[0].x, q.y - p[0].y) < tol * 1.6) return i; } else if (x.t === 'text') { if (Math.abs(q.x - p[0].x) < Math.max(1, plain(x.s).length) * tol * 0.55 + tol && Math.abs(q.y - p[0].y) < tol * 1.3) return i; } else if (x.t === 'box' || x.t === 'ellipse') {
      if (p.length < 2) continue;
      const r = rect(p[0], p[1]);
      if (q.x > r.x - tol && q.x < r.x + r.w + tol && q.y > r.y - tol && q.y < r.y + r.h + tol) return i;
    } else if (p.some((a, j) => (p[j + 1] || (x.z && j === p.length - 1)) && segDist(q, a, p[j + 1] || p[0]) < tol)) return i;
  }
  return null;
}
const corners = p => [p[0], { x: p[1].x, y: p[0].y }, p[1], { x: p[0].x, y: p[1].y }];
function handles(i, m) {
  const x = mk.marks[i], p = x ? pts(m, x) : [];
  if (!x || x.t === 'point' || x.t === 'text') return [];
  if (x.t === 'box' || x.t === 'ellipse') return p.length < 2 ? [] : corners(p);
  return isAuto(x) ? pts(m, x, 'k') : p;          // 自動畫的：只有錨點能拖（放開後重新沿著交界畫）
}
function reshape(i, n, q, o, m, k) {
  const x = mk.marks[i], p = o.map(v => ({ ...v }));
  if (isAuto(x)) { p[n] = q; return set(i, { k: flat(m, p) }, true); }
  if (x.t === 'box' || x.t === 'ellipse') {
    const r = x.t === 'box' && ratio(x.r, m);
    if (r) {                                      // 照比例：對角固定，寬決定高
      const f = corners(p)[(n + 2) % 4], W = Math.max(8, Math.abs(q.x - f.x), Math.abs(q.y - f.y) / r);
      return set(i, { p: flat(m, [f, { x: f.x + (q.x >= f.x ? W : -W), y: f.y + (q.y >= f.y ? W * r : -W * r) }]), mag: null }, true);
    }
    if (n === 0 || n === 3) p[0].x = q.x; else p[1].x = q.x;
    if (n === 0 || n === 1) p[0].y = q.y; else p[1].y = q.y;
    return set(i, { p: flat(m, p), mag: null }, true);
  }
  p[n] = (x.t === 'line' || x.t === 'measure') && p.length === 2 ? level(q, p[1 - n], k) : q;
  set(i, { p: flat(m, p) }, true);
}
/** 接近水平、垂直就拉正 */
const level = (q, o, k) => (Math.abs(q.y - o.y) < 6 / k ? { x: q.x, y: o.y } : Math.abs(q.x - o.x) < 6 / k ? { x: o.x, y: q.y } : q);

export function markDrag(e, atf, k, m, focus) {
  mk.m = m;
  const s = atf(e), tool = mk.tool, pos = v => { const r = v.currentTarget.getBoundingClientRect(); return { x: (v.clientX - r.left) / k, y: (v.clientY - r.top) / k }; };
  if (tool === 'select') {
    let i = mk.sel, n = i == null ? -1 : handles(i, m).findIndex(p => Math.hypot(p.x - s.x, p.y - s.y) < 10 / k);
    if (n < 0) { i = hit(s, m, 8 / k); if (i !== mk.sel) deselect(); if (i != null && mk.marks[i]) mk.sel = i; mk.fresh = null; emit(); if (i == null) return; }
    const x = mk.marks[i], o = n >= 0 && isAuto(x) ? pts(m, x, 'k') : pts(m, x), ka = pts(m, x, 'k');
    return drag(e, { min: 3, move: v => {
      const q = pos(v), d = p => ({ x: p.x + q.x - s.x, y: p.y + q.y - s.y });
      if (n >= 0) reshape(i, n, q, o, m, k); else set(i, { p: flat(m, o.map(d)), ...(isAuto(x) && { k: flat(m, ka.map(d)) }) }, true);
    }, end: (v, moved) => { focus(); if (!moved) return; const y = mk.marks[i]; if (n >= 0 && isAuto(y)) runTrace(pts(m, y, 'k'), y.e ?? true, i, m); else save(); } });
  }
  let end = s;
  drag(e, { min: 4, move: v => {
    let q = pos(v);
    if (tool === 'point' || tool === 'text' || (tool === 'trace' && !autoTrace())) return;
    if (tool === 'line' || tool === 'measure') q = level(q, s, k);
    const r = tool === 'box' && ratio(boxRatio(), m);
    if (r) { const W = Math.max(Math.abs(q.x - s.x), Math.abs(q.y - s.y) / r); q = { x: s.x + (q.x >= s.x ? W : -W), y: s.y + (q.y >= s.y ? W * r : -W * r) }; }
    end = q;
    mk.draft = { t: tool, p: flat(m, [s, q]), ...(tool === 'box' && boxRatio() !== 'free' && { r: boxRatio() }) };
    emit();
  }, end: (v, moved) => {
    const q = moved ? end : s, d = mk.draft;
    mk.draft = null;
    let typing = false;
    if (tool === 'point') add({ t: 'point', p: flat(m, [pos(v)]) });
    else if (tool === 'text') { mk.marks = [...mk.marks.filter(x => x.t !== 'text' || (x.s || '').trim()), { t: 'text', p: flat(m, [pos(v)]), s: '' }]; mk.sel = mk.fresh = mk.marks.length - 1; typing = true; } else if (tool === 'trace' && autoTrace()) {
      if (mk.busy) return;
      const more = moved ? [s, q] : [q], x = mk.auto != null && mk.marks[mk.auto];
      if (x && isAuto(x)) runTrace([...pts(m, x, 'k'), ...more], x.e ?? true, mk.auto, m); else runTrace(more, !moved, null, m);   // 修正：線也要經過這裡
    } else if (tool === 'trace') {
      const t = mk.trace, p = pos(v), near = a => Math.hypot(p.x - a.x, p.y - a.y) < 10 / k;
      if (t.length >= 3 && near(t[0])) finishTrace(m, true); else if (t.length >= 2 && near(t[t.length - 1])) finishTrace(m); else mk.trace = [...t, p];
    } else if (tool === 'arrow' && !moved) { add({ t: 'arrow', p: flat(m, [s, { x: s.x - 46 / k, y: s.y - 34 / k }]) }); typing = true; } else if (moved && d) { if (tool === 'line') d.a = true; add(d); typing = ['arrow', 'box', 'ellipse'].includes(tool); }
    if (!typing) { mk.fresh = null; focus(); }
    emit();
  } });
}
/** 自動沿著交界畫分界線（引擎找）；i＝改掉這一條，不然新增一條並進入修正 */
async function runTrace(anchors, extend, i, m) {
  const path = photoPath(), c = m.content || [0, 0, m.w, m.scan_h || m.h];
  mk.busy = true; emit();
  try {
    const r = await api('trace_edge', { path, pts: anchors.map(p => [f5(p.x / m.w), f5(p.y / m.h)]), extend, area: [c[0] / m.w, c[1] / m.h, c[2] / m.w, c[3] / m.h] });
    if (!r.points || r.points.length < 2) throw 0;
    if (path !== photoPath()) return;
    if (i != null && mk.marks[i]) { mk.sel = i; set(i, { p: r.points.flat(), k: flat(m, anchors) }); } else {
      add({ t: 'trace', p: r.points.flat(), k: flat(m, anchors), e: extend ? null : false });
      mk.fresh = null;
      if (mk.tool === 'trace') mk.auto = mk.sel;
    }
  } catch { if (i != null) loadMarksKeep(i); say(T('這裡找不到明顯的交界：可以關掉「自動找交界」一下一下點')); } finally { mk.busy = false; emit(); }
}
function loadMarksKeep(i) { const x = (opt('marks') || [])[i]; if (x) set(i, clone(x), true); }
function dropAnchor(m) {
  const x = mk.marks[mk.auto], a = pts(m, x, 'k');
  if (a.length <= 1 || (x.e === false && a.length <= 2)) { mk.sel = mk.auto; mk.auto = null; return remove(); }
  runTrace(a.slice(0, -1), x.e ?? true, mk.auto, m);
}
async function locate(i, small, m) {
  mk.busy = true; emit();
  const r = await api('locate_photo', { big: photoPath(), small }).catch(() => null), b = r && r.found && r.found.box;
  mk.busy = false;
  if (!b || b.length !== 4 || !mk.marks[i]) return say(T('在這張照片裡找不到那張照片拍的地方（可能不是同一個位置，或倍率差太多）'));
  mk.sel = i;
  set(i, { p: b.map(f5), r: null, mag: null });
  say(T('已對準那張照片拍的範圍'));
}
/** 框照倍率定大小：框寬＝原圖寬 × 原倍率 ÷ 想要的倍率（不知道原倍率就照比例尺換算），高照比例；中心不動 */
function setBoxMag(i, mag, m) {
  const x = mk.marks[i], own = photoMag(m), s = pixelScale(), p = pts(m, x);
  if (!mag || (!own && !s) || p.length < 2) return set(i, { mag });
  const c = rect(p[0], p[1]), w = Math.min(m.w, own ? m.w * own / mag : refMM() * 1e6 / (mag * s.nm)), k = w * (ratio(x.r || 'photo', m) || c.h / Math.max(c.w, 1));
  const x0 = clamp(c.x + c.w / 2 - w / 2, 0, m.w - w), y0 = clamp(c.y + c.h / 2 - k / 2, 0, Math.max(0, m.h - k));
  set(i, { mag, p: flat(m, [{ x: x0, y: y0 }, { x: x0 + w, y: y0 + k }]), r: x.r || 'photo' });
  if (own > mag) say(T('這張照片本身的倍率就比這個高'));
}
/** 鍵盤：Esc 一步一步退回、Enter 完成、Delete 刪除、方向鍵微調。回傳有沒有用到 */
export function markKey(e, m) {
  if (e.key === 'Escape') {
    if (mk.tool !== 'select') { mk.trace.length >= 2 ? finishTrace(m) : (mk.trace = []); mk.draft = null; setTool('select'); } else if (mk.sel != null) deselect(); else S.photoEditing = false;
  } else if (e.key === 'Enter') { if (mk.trace.length) finishTrace(m); else if (mk.auto != null) setTool('select'); } else if (e.key === 'Delete' || e.key === 'Backspace') { if (mk.trace.length) mk.trace = mk.trace.slice(0, -1); else if (mk.auto != null) dropAnchor(m); else remove(); } else {
    const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key], x = mk.marks[mk.sel], n = e.shiftKey ? 10 : 1;
    if (!d || !x) return false;
    const mv = p => ({ x: p.x + d[0] * n, y: p.y + d[1] * n });
    set(mk.sel, { p: flat(m, pts(m, x).map(mv)), ...(isAuto(x) && { k: flat(m, pts(m, x, 'k').map(mv)) }) });
  }
  emit();
  return true;
}

// ── 畫面上的樣子（編輯用；成品圖是引擎畫的，樣子一樣）──
const EL = new Set('H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg Tl Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu Am'.split(' '));
/** 化學式的數字自動變下標（和引擎 formula_text 一樣）；有 $…$ 就照寫的 */
function segs(s) {
  if (s.includes('$')) return parse(s);
  const out = [];
  let o = 0;
  for (const m of s.matchAll(/(?:[([]?[A-Z][a-z]?(?:,[A-Z][a-z]?)*[)\]]?\d*(?:\.\d+)?)+/g)) {
    const w = m[0], sy = w.match(/[A-Z][a-z]?/g) || [];
    if (sy.length < 2 || !/\d/.test(w) || !sy.every(x => EL.has(x))) continue;
    out.push({ t: s.slice(o, m.index), s: 0 });
    for (const p of w.matchAll(/([A-Za-z)\]([,]+)|(\d+(?:\.\d+)?)/g)) out.push({ t: p[0], s: p[2] ? -1 : 0 });
    o = m.index + w.length;
  }
  out.push({ t: s.slice(o), s: 0 });
  return out.filter(x => x.t);
}
const Label = ({ s, x, y, a = 'start', b = 0, size, fill }) => h('text', { x, y: y + b * size, 'text-anchor': a, 'font-size': size, fill, class: 'mlabel' }, (() => {
  let d = 0;
  return segs(s).map(p => { const to = p.s === 1 ? -0.36 : p.s === -1 ? 0.18 : 0, dy = (to - d) * size; d = to; return h('tspan', { dy: dy || undefined, 'font-size': p.s ? size * 0.72 : size, 'font-style': p.i ? 'italic' : undefined }, p.t); });
})());
const head = (t, f, n) => { const a = Math.atan2(t.y - f.y, t.x - f.x), q = d => `${t.x - n * Math.cos(a + d)} ${t.y - n * Math.sin(a + d)}`; return `M${t.x} ${t.y}L${q(-0.38)}L${q(0.38)}z`; };
function shape(x, p) {
  if (x.t === 'box' || x.t === 'ellipse') {
    if (p.length < 2) return '';
    const r = rect(p[0], p[1]);
    return x.t === 'box' ? `M${r.x} ${r.y}h${r.w}v${r.h}h${-r.w}z` : `M${r.x} ${r.y + r.h / 2}a${r.w / 2} ${r.h / 2} 0 1 0 ${r.w} 0a${r.w / 2} ${r.h / 2} 0 1 0 ${-r.w} 0z`;
  }
  if (x.t === 'point') return `M${p[0].x - 7} ${p[0].y}a7 7 0 1 0 14 0a7 7 0 1 0 -14 0z`;
  if (x.t === 'text') return `M${p[0].x - 20} ${p[0].y - 9}h40v18h-40z`;
  return 'M' + p.map(q => `${q.x.toFixed(1)} ${q.y.toFixed(1)}`).join('L') + (x.z ? 'z' : '');
}
function One({ x, i, m, k, nm }) {
  const p = pts(m, x).map(q => ({ x: q.x * k, y: q.y * k }));
  if (!p.length) return null;
  const col = (COLORS().find(c => c[0] === (x.c || choice('mark_color'))) || ['', '', '#fff'])[2], W = opt('mark_lw') || 'normal', Z = opt('mark_size') || 'normal';
  const lw = 1.5 * lineF((LW[W] ?? 1) + rel(x.lw, W, LW)), zl = (SZ[Z] ?? 1) + rel(x.sz, Z, SZ), sf = sizeF(zl), size = 12 * textF(zl), st = { fill: 'none', stroke: col, 'stroke-width': lw, 'stroke-linejoin': 'round', 'stroke-dasharray': dashed(x) ? '5 3' : undefined };
  const lab = (s, a, an, b) => s && h(Label, { s, x: a.x, y: a.y, a: an, b, size, fill: col }), [a, b] = p, out = [];
  if (i === mk.sel) out.push(h('path', { d: shape(x, p), class: 'msel' }));
  if (x.t === 'point') {
    const r = 6 * sf, n = mk.marks.slice(0, i + 1).filter(y => y.t === 'point').length;
    out.push(h('path', { d: `M${a.x - r} ${a.y}H${a.x + r}M${a.x} ${a.y - r}V${a.y + r}`, ...st, 'stroke-dasharray': undefined }), lab(x.s || String(n || 1), { x: a.x + r + 1, y: a.y - 3 }));
  } else if (x.t === 'text') out.push(lab(x.s || T('文字'), a, 'middle', 0.35));
  else if (['line', 'arrow', 'measure'].includes(x.t)) {
    if (!b) return null;
    out.push(h('path', { d: `M${a.x} ${a.y}L${b.x} ${b.y}`, ...st, 'stroke-dasharray': x.t === 'line' ? st['stroke-dasharray'] : undefined }));
    const tip = (t, f, n) => out.push(h('path', { d: head(t, f, n * sf), fill: col }));
    if (x.t === 'line') { if (x.a !== false) tip(b, a, 8); out.push(lab(x.s, { x: a.x, y: a.y - 4 }, 'middle')); }
    if (x.t === 'arrow') {
      const dx = b.x - a.x, dy = b.y - a.y;
      tip(a, b, 9);
      out.push(lab(x.s, b, dx > Math.abs(dy) * 0.4 ? 'start' : -dx > Math.abs(dy) * 0.4 ? 'end' : 'middle', dy > Math.abs(dx) * 0.4 ? 0.9 : -dy > Math.abs(dx) * 0.4 ? -0.2 : 0.35));
    }
    if (x.t === 'measure') {
      tip(a, b, 8); tip(b, a, 8);
      const v = nm && Math.hypot(b.x - a.x, b.y - a.y) / k * nm, up = Math.abs(b.x - a.x) < Math.abs(b.y - a.y);
      out.push(lab(x.s || (v ? (v >= 1e6 ? g(v / 1e6, 3) + ' mm' : v >= 1e3 ? g(v / 1e3, 3) + ' μm' : g(v, 3) + ' nm') : ''), { x: (a.x + b.x) / 2 + (up ? 5 : 0), y: (a.y + b.y) / 2 - (up ? 0 : 4) }, up ? 'start' : 'middle', up ? 0.35 : 0));
    }
  } else {
    out.push(h('path', { d: shape(x, p), ...st }));
    if (x.s && b && x.t !== 'trace') { const r = rect(a, b); out.push(x.t === 'box' ? lab(x.s, { x: r.x, y: r.y - 3 }) : lab(x.s, { x: r.x + r.w * 0.86 + 3, y: r.y + r.h * 0.14 - 3 })); }
    if (x.s && x.t === 'trace') out.push(lab(x.s, { x: p[p.length - 1].x + 5, y: p[p.length - 1].y }, 'start', 0.35));
  }
  return h('g', { class: 'mark' }, out);
}
export function MarkLayer({ m, k, nm }) {
  const dots = [...mk.trace, ...(mk.sel != null ? handles(mk.sel, m) : [])];
  return h('svg', { class: 'layer', width: m.w * k, height: m.h * k }, mk.marks.map((x, i) => h(One, { key: i, x, i, m, k, nm })), mk.draft && h(One, { key: 'draft', x: mk.draft, i: -1, m, k, nm }),
    mk.trace.length > 0 && h('path', { d: 'M' + mk.trace.map(q => `${q.x * k} ${q.y * k}`).join('L'), fill: 'none', stroke: 'var(--accent)', 'stroke-width': 1.5, 'stroke-dasharray': '5 3' }), dots.map(q => h('circle', { cx: q.x * k, cy: q.y * k, r: 4.5, class: 'grip' })));
}

// ── 工具列 ──
const Dots = ({ cur, on, tip }) => h('span', { class: 'dots' }, h('button', { title: tip, class: cx('auto', cur === 'auto' && 'on'), onclick: () => on(null) }), COLORS().map(([id, name, c]) => h('button', { key: id, title: name + (id === 'red' ? T('（深色底上不顯眼，色盲也不易分辨，少用）') : ''), class: cur === id ? 'on' : '', style: { background: c }, onclick: () => on(id) })));
const HOLD = { point: '編號（空白時自動）', measure: '長度（空白時自動）', arrow: '物相、裂紋…', box: '例如 Fig. 3b', ellipse: '例如 Initiation site' };
export function MarkTools({ m, focus }) {
  const i = mk.sel, x = i != null ? mk.marks[i] : null, tool = mk.tool, W = opt('mark_lw') || 'normal', Z = opt('mark_size') || 'normal';
  const pick = t => { if (tool === 'trace' && mk.trace.length) finishTrace(m); setTool(t); if (t !== 'select') deselect(); emit(); focus(); };
  const isBox = tool === 'box' || (x && x.t === 'box');
  const setRatio = v => {
    saveSetting('markBoxRatio', v);
    if (!x || x.t !== 'box') return;
    const r = ratio(v, m), p = pts(m, x), kv = { r: v === 'free' ? null : v };
    if (r) { const c = { x: (p[0].x + p[1].x) / 2, y: (p[0].y + p[1].y) / 2 }, w = Math.abs(p[1].x - p[0].x); kv.p = flat(m, [{ x: c.x - w / 2, y: c.y - w * r / 2 }, { x: c.x + w / 2, y: c.y + w * r / 2 }]); }
    set(i, kv);
  };
  const step = (r, w) => T('現在：{0}（全部變了跟著移）', w ? (r > 0 ? T('比全部粗 {0} 檔', r) : T('比全部細 {0} 檔', -r)) : r > 0 ? T('比全部大 {0} 檔', r) : T('比全部小 {0} 檔', -r));
  const more = e => {
    const sec = (key, base, lv, list, w) => { const r = rel(x[key], base, lv), all = lv[base] ?? 1; return [{ head: w ? T('粗細') : T('大小') }, { t: T('跟著全部'), check: !x[key], on: () => set(i, { [key]: null }) }, r !== 0 && { t: step(r, w), off: true }, ...list.map(([id, name]) => ({ t: name, check: !!x[key] && all + r === lv[id], on: () => set(i, { [key]: relText(lv[id] - all) }) }))]; };
    menuAt(e, [...sec('lw', W, LW, weights(), true), ...sec('sz', Z, SZ, sizes(), false), isAuto(x) && null, isAuto(x) && { t: T('改成手動調整（每個點都能拖）'), on: () => { mk.auto = null; set(i, { k: null, e: null }); } }]);
  };
  const find = e => { const ds = docsOf('photo').filter(d => photoPathOf(d.ref) !== photoPath()); menuAt(e, [ds.length && { head: T('圖庫') }, ...ds.map(d => ({ t: d.name, on: () => locate(i, photoPathOf(d.ref), m) })), ds.length && null, { t: T('選擇照片檔…'), on: () => pickImage(p => locate(i, p, m)) }].filter(v => v !== 0)); };
  const bring = e => { const ds = docsOf('linescan'); menuAt(e, ds.length ? ds.map(d => ({ t: d.name, on: async () => {
    const f = await scanFrom(docOf(d.ref)), j = mk.marks.findIndex(y => y.t === 'line');
    if (!f) return;
    if (j >= 0) { mk.sel = j; set(j, { p: f }); } else { add({ t: 'line', p: f, c: 'yellow', a: true }); mk.fresh = null; setTool('select'); emit(); }
  } })) : [{ t: T('圖庫裡沒有線掃圖'), off: true }]); };
  return h('div', { class: 'mtools' },
    h('div', { class: 'row' }, h(Seg, { v: tool, items: TOOLS().map(([id, ic, tip]) => [id, h(Icon, { n: ic }), tip]), on: pick }), h('span', { class: 'dim' }, short(tool))),
    h('div', { class: 'row' }, tool === 'trace' ? [h(Check, { v: autoTrace(), on: v => { saveSetting('markAutoTrace', v); if (mk.trace.length) finishTrace(m); }, tip: T('開啟時沿著照片的明暗自動描出交界') }, T('自動找交界')), mk.busy && h(Spin), mk.auto != null && h(Btn, { small: true, on: () => { setTool('select'); emit(); focus(); }, tip: T('修正中：線不對的地方點一下，線就改成經過那裡；Backspace 取消上一點；Esc 或 Enter 也是完成') }, T('完成修正'))]
      : isBox ? [h('span', { class: 'dim' }, T('比例')), h(Sel, { v: x && x.t === 'box' ? x.r || 'free' : boxRatio(), items: RATIOS(), on: setRatio, tip: T('局部放大的框選「同照片」：同一台儀器拍的放大照片和這張比例一樣') }),
        x && x.t === 'box' && [h('span', { class: 'row', key: 'mag' + i, title: T('打放大照片的倍率（例如 2000）：框就照倍率定大小，標出那張照片拍的範圍') }, h(NumField, { v: x.mag, on: v => setBoxMag(i, v, m), prompt: T('倍率'), w: 58 }), h('span', { class: 'dim' }, '×')),
          h(Btn, { small: true, on: find, tip: T('選放大照片（或面掃的照片）：Pearlite 在這張照片裡找它拍的地方，框直接對準（照倍率縮放後比對）') }, T('找位置'), h(Icon, { n: 'down', s: 10 })), mk.busy && h(Spin)]]
        : tool === 'line' || (x && x.t === 'line') ? h(Btn, { small: true, on: bring, tip: T('用某張線掃圖上設好的掃描線（同一張照片時位置完全一樣）') }, T('從線掃圖帶入'), h(Icon, { n: 'down', s: 10 })) : null),
    x ? h('div', { class: 'row wrap', key: 'sel' }, h('b', null, short(x.t)), h('div', { class: 'mtext', key: 't' + i }, h(RichField, { v: x.s || '', prompt: T(HOLD[x.t] || '文字'), autofocus: mk.fresh === i && ['text', 'arrow', 'box', 'ellipse'].includes(x.t),
      on: v => set(i, { s: v || (x.t === 'text' ? '' : null) }, x.t === 'text' && !v), commit: () => { mk.fresh = null; setTool('select'); emit(); focus(); } })),
    x.t === 'line' && h(Check, { v: x.a !== false, on: v => set(i, { a: v }), tip: T('終點畫箭頭（掃描方向）') }, T('箭頭')), ['line', 'box', 'ellipse', 'trace'].includes(x.t) && h(Check, { v: dashed(x), on: v => set(i, { d: v }) }, T('虛線')),
    x.t === 'trace' && [h(Check, { v: !!x.z, on: v => set(i, { z: v || null }), tip: T('頭尾接起來，圈出一塊區域（例如斷口的疲勞區、瞬斷區）') }, T('閉合')), isAuto(x) && mk.auto !== i && h(Btn, { small: true, on: () => { saveSetting('markAutoTrace', true); mk.tool = 'trace'; mk.auto = i; emit(); }, tip: T('在線不對的地方點一下，線就改成經過那裡（也可以直接拖線上的小圓點）') }, T('修正'))],
    h(Dots, { cur: x.c || 'auto', on: c => set(i, { c }), tip: T('跟著全部') }), h(IBtn, { icon: 'list', on: more, tip: T('這一個的粗細、大小（平常跟著全部；「全部」在沒選標註時設定）') }), h('span', { class: 'grow' }), h(IBtn, { icon: 'trash', on: remove, tip: T('刪掉這個標註（Delete）') }))
      : h('div', { class: 'row wrap', key: 'all' }, h('span', { class: 'dim' }, T('全部')), h(Dots, { cur: choice('mark_color') || 'auto', on: c => setOption('mark_color', c), tip: T('自動：看照片亮暗選白或黑') }),
        h(Seg, { v: W, items: weights(), on: v => setOption('mark_lw', v === 'normal' ? null : v), tip: T('粗細：細 0.6、中 1、粗 1.5 pt') }), h(Seg, { v: Z, items: shortSizes(), on: v => setOption('mark_size', v === 'normal' ? null : v), tip: T('標註符號和文字的大小') }), h('span', { class: 'grow' }), mk.marks.length > 0 && h('span', { class: 'dim' }, T('{0} 個', mk.marks.length))));
}
