// 照片＋比例尺：讀比例、裁切、量比例尺、比例尺小卡（對照 Mac 版的 Micrograph.swift）
import { api, Btn, clamp, drag, emit, Field, g, h, host, hosted, IBtn, Icon, imgURL, L, menuAt, num, NumField, Sel, Seg, Spin, Switch, T, tr, upload, useEffect, useRef, useSize, useState } from './lib.js';
import { choice, getDoc, importPhoto, opt, optOr, photoName, photoPath, pickImage, S, saveSetting, say, setOption, setOptions, setOptionsLive, setting, spec } from './core.js';
import { MarkLayer, MarkTools, closeMarks, loadMarks, markDrag, markKey, mk } from './marks.js';


// ── 照片、照片資訊（記住，換張才重讀）──
const imgs = new Map(), metas = new Map();
export function photo(rel = photoPath()) {
  if (!rel) return null;
  if (!imgs.has(rel)) {
    const im = new Image(), o = { url: imgURL(rel), w: 0, h: 0, img: im };
    imgs.set(rel, o);
    im.onload = () => { o.w = im.naturalWidth; o.h = im.naturalHeight; emit(); };
    im.onerror = () => { o.bad = true; emit(); };
    im.src = o.url;
  }
  return imgs.get(rel);
}
export async function loadMeta(rel = photoPath()) {
  if (!rel) return null;
  if (!metas.has(rel)) metas.set(rel, null);
  if (!metas.get(rel)) { try { metas.set(rel, await api('photo_meta', { path: rel })); emit(); } catch { return null; } }
  return metas.get(rel);
}
export function meta() { const p = photoPath(); if (p && !metas.has(p)) loadMeta(p); return (p && metas.get(p)) || null; }

// ── 比例：每像素幾 nm、從哪裡來 ──
export const refMM = () => num(optOr('ref_mm')) || (spec() && spec().photo && spec().photo.refMM) || 127;
const pos = k => { const v = num(opt(k)); return v > 0 ? v : null; };
export function scaleSource() {
  const s = choice('scale_src'), m = meta();
  if (['meta', 'mag', 'hfw', 'measure'].includes(s) && !(s === 'meta' && !(m && m.nm))) return s;
  return m && m.nm ? 'meta' : 'measure';
}
export const photoMag = m => (scaleSource() === 'mag' && pos('mag')) || (m.mag > 0 ? m.mag : m.mag_name || null);
export function pixelScale() {
  const m = meta();
  if (!m) return null;
  switch (scaleSource()) {
    case 'mag': return pos('mag') && { nm: refMM() * 1e6 / (pos('mag') * m.w), source: T('放大倍率 {0}×', g(pos('mag'))) };
    case 'hfw': return pos('hfw_um') && { nm: pos('hfw_um') * 1e3 / m.w, source: T('視野寬 {0} μm', g(pos('hfw_um'))) };
    case 'measure': return pos('nm') && { nm: pos('nm'), source: T('手動量測') };
    default: return m.nm > 0 ? { nm: m.nm, source: m.source || T('照片資訊') } : null;
  }
}
export function aspect() { const p = (choice('aspect_ratio') || '').split(':').map(parseFloat); return p.length === 2 && p[0] > 0 && p[1] > 0 ? p[1] / p[0] : null; }
const content = m => m.content || [0, 0, m.w, m.scan_h || m.h];
/** 用到的範圍（原圖像素）：和引擎的 _crop_px 一樣 */
export function cropRect(m) {
  const c = opt('crop');
  if (Array.isArray(c) && c.length === 4) {
    const x0 = Math.max(0, Math.min(c[0], c[2]) * m.w), x1 = Math.min(m.w, Math.max(c[0], c[2]) * m.w), y0 = Math.max(0, Math.min(c[1], c[3]) * m.h), y1 = Math.min(m.h, Math.max(c[1], c[3]) * m.h);
    if (x1 - x0 > 8 && y1 - y0 > 8) return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
  }
  const a = content(m), r = { x: a[0], y: a[1], w: a[2] - a[0], h: a[3] - a[1] }, want = aspect();
  if (want) {
    if (r.h / r.w > want) { const n = r.w * want; r.y += (r.h - n) / 2; r.h = n; } else { const n = r.h / want; r.x += (r.w - n) / 2; r.w = n; }
  }
  return r;
}
const f5 = v => Math.round(v * 1e5) / 1e5;
function setCrop(r, m, live) { const kv = { crop: [f5(r.x / m.w), f5(r.y / m.h), f5((r.x + r.w) / m.w), f5((r.y + r.h) / m.h)] }; live ? setOptionsLive(kv) : setOptions(kv); }
export const aspects = () => [['orig', tr('原始 ').trim()], ['1:1', '1:1'], ['5:4', '5:4'], ['4:3', '4:3'], ['3:2', '3:2'], ['16:9', '16:9'], ['4:5', T('4:5（直）')], ['3:4', T('3:4（直）')], ['2:3', T('2:3（直）')]];
const NICE = [];
for (let e = -2; e <= 7; e++) for (const k of [1, 2, 5]) NICE.push(+(k * 10 ** e).toPrecision(3));
/** 比例尺自動的長度：1／2／5 的整數、不超過照片寬的 22%（和引擎一樣） */
function autoBar() { const m = meta(), s = pixelScale(); if (!m || !s) return null; const w = cropRect(m).w * s.nm; return NICE.filter(v => v <= 0.22 * w).pop() || NICE[0]; }
export const lengthText = nm => (nm >= 1e6 ? g(nm / 1e6) + ' mm' : nm >= 1e3 ? g(nm / 1e3) + ' μm' : g(nm) + ' nm');
/** 「5.00 µm」「500nm」→ nm（文字辨識常把 µ 讀成 u；SEM 的比例尺不會是 pm，讀成 pm 多半是 µm） */
export function parseLength(s) {
  const m = String(s).replace(/,/g, '.').match(/(\d+(?:\.\d+)?)\s*(nm|µm|μm|um|mm|pm)/);
  return m ? +m[1] * ({ nm: 1, mm: 1e6 }[m[2]] || 1e3) : null;
}

// ── 加照片、自動找比例 ──
export async function addMicrograph(path) {
  const key = spec() && spec().photo && spec().photo.key, serial = S.serial, rel = key && await importPhoto(path);
  if (!rel || serial !== S.serial) return;
  setOptions({ [key]: rel, crop: null, nm: null, sb_nm: null, scale_src: null, mag: null, hfw_um: null, crop_fw: null });
  calibrate();
}
export function removePhoto() { S.photoEditing = false; setOption(spec().photo.key, null); }
export async function calibrate() {
  const serial = S.serial, m = await loadMeta();
  if (!m || serial !== S.serial) return;
  const cut = m.scan_h ? T('。已排除下方資訊列') : '';
  if (m.nm > 0) return say(T('讀到{0}：每像素 {1} nm{2}', m.source || T('照片資訊'), g(m.nm, 3), cut));
  if (m.mag_name && pos('mag') === null) {
    setOptions({ scale_src: 'mag', mag: m.mag_name, ref_mm: num(setting('lastRefMM')) || refMM() });
    const i = Object.entries(setting('instruments', {})).find(e => Math.abs(e[1] - refMM()) < 1e-6);
    return say(T('依檔名的 {0}× 和「{1}」換算比例{2}', m.mag_name, i ? i[0] : T('SEM 標準（127 mm）'), cut));
  }
  const v = m.bar && m.bar[2] > m.bar[0] && await readBar(photoPath(), m);
  if (serial !== S.serial) return;
  if (v) {
    const nm = v / (m.bar[2] - m.bar[0]);
    setOptions({ nm: Math.round(nm * 1e4) / 1e4, scale_src: 'measure' });
    return say(T('已讀取照片上的比例尺：{0}，每像素 {1} nm{2}', lengthText(v), g(nm, 3), cut));
  }
  S.microMode = 'measure'; S.photoEditing = true;
  say(T('照片裡沒有比例資訊：拖一條線蓋住照片上原本的比例尺，再打它的長度'));
}
/** 讀原本比例尺旁邊的字：把那一小塊放大，交給 Windows 內建的文字辨識，取離比例尺最近、讀得出長度的那一段 */
async function readBar(rel, m) {
  if (!hosted && !window.devHost) return null;
  const [x0, y, x1, th] = m.bar, len = x1 - x0, px = Math.max(40, len * 0.6), py = Math.max(48, m.h / 22);
  const x = Math.max(0, x0 - px), t = Math.max(0, y - py), w = Math.min(m.w, x1 + px) - x, k = Math.min(m.h, y + th + py) - t;
  const im = new Image();
  im.src = imgURL(rel);
  try {
    await im.decode();
    const s = clamp(1600 / w, 1, 3), c = document.createElement('canvas');
    c.width = Math.round(w * s); c.height = Math.round(k * s);
    c.getContext('2d').drawImage(im, x, t, w, k, 0, 0, c.width, c.height);
    const path = await upload(await new Promise(ok => c.toBlob(ok, 'image/png')), 'bar.png'), r = await host('ocr', { path });
    const cxx = ((x0 + x1) / 2 - x) * s, cy = (y - t) * s;
    return (r.lines || []).map(l => [parseLength(l[0]), Math.hypot(l[1] + l[3] / 2 - cxx, l[2] + l[4] / 2 - cy)]).filter(e => e[0]).sort((a, b) => a[1] - b[1]).map(e => e[0])[0] || null;
  } catch { return null; }
}
/** 素材資料夾整批做照片圖：比例照 照片資訊 → 檔名的倍率 → 照片上的比例尺；都沒有＝null */
export async function calibrated(rel) {
  const m = await loadMeta(rel);
  if (!m) return null;
  if (m.nm > 0) return {};
  if (m.mag_name) return { scale_src: 'mag', mag: m.mag_name, ref_mm: num(setting('lastRefMM')) || 127 };
  const v = m.bar && m.bar[2] > m.bar[0] && await readBar(rel, m);
  return v ? { nm: Math.round(v / (m.bar[2] - m.bar[0]) * 1e4) / 1e4, scale_src: 'measure' } : null;
}
export const markCount = () => (Array.isArray(opt('marks')) && opt('marks').length) || (opt('scanline') ? 1 : 0);
const edit = mode => { S.microMode = mode; S.photoEditing = true; emit(); };

// ── 畫在照片上的框、線（SVG；座標＝畫面像素）──
export function CropLayer({ m, k, r, handles, line, label }) {
  const W = m.w * k, H = m.h * k, y = m.scan_h ? m.scan_h * k : null;
  return h('svg', { class: 'layer', width: W, height: H },
    y !== null && [h('defs', null, h('pattern', { id: 'hatch', width: 8, height: 8, patternUnits: 'userSpaceOnUse', patternTransform: 'rotate(45)' }, h('path', { d: 'M0 0V8', stroke: 'rgba(255,149,0,.75)', 'stroke-width': 1.5 }))), h('rect', { x: 0, y, width: W, height: H - y, fill: 'url(#hatch)' })],
    r && [h('path', { d: `M0 0H${W}V${H}H0zM${r.x * k} ${r.y * k}v${r.h * k}h${r.w * k}v${-r.h * k}z`, fill: 'rgba(0,0,0,.45)' }), h('rect', { x: r.x * k, y: r.y * k, width: r.w * k, height: r.h * k, fill: 'none', stroke: '#fff', 'stroke-width': handles ? 1.5 : 1 })],
    r && handles && [0, 1, 2, 3].map(i => h('rect', { x: (r.x + (i % 2 ? r.w : 0)) * k - 6, y: (r.y + (i > 1 ? r.h : 0)) * k - 6, width: 12, height: 12, rx: 3, class: 'grip' })),
    line && [['rgba(0,0,0,.4)', 4], ['var(--accent)', 2]].map(([c, w]) => h('path', { d: `M${line[0].x * k} ${line[0].y * k}L${line[1].x * k} ${line[1].y * k}`, stroke: c, 'stroke-width': w })),
    line && line.map(p => h('circle', { cx: p.x * k, cy: p.y * k, r: 6, class: 'grip' })),
    line && label && h(Pill, { x: (line[0].x + line[1].x) / 2 * k, y: Math.min(line[0].y, line[1].y) * k - 16, t: label }));
}
export const Pill = ({ x, y, t }) => { const w = [...t].reduce((a, c) => a + (c.charCodeAt(0) > 255 ? 12 : 7), 14); return h('g', null, h('rect', { x: x - w / 2, y: y - 10, width: w, height: 20, rx: 10, fill: 'var(--accent)' }), h('text', { x, y: y + 4, class: 'pilltext', 'text-anchor': 'middle' }, t)); };

// ── 設定面板「數據」裡的照片 ──
export function MicroBlock() {
  const p = photo(), m = meta(), n = markCount();
  if (!p) return null;
  if (!m || !p.w) return h('div', { class: 'block' }, p.bad ? h('small', null, T('找不到這張照片的檔案')) : h(Spin));
  const th = Math.min(150, 290 * m.h / m.w), k = th / m.h;
  return h('div', { class: 'block' },
    h(PhotoHead, { add: addMicrograph }),
    h('button', { class: 'pthumb', title: T('在畫布上調整裁切範圍'), onclick: () => edit('crop'), style: { width: m.w * k + 'px', height: th + 'px' } }, h('img', { src: imgURL(photoPath(), 600), draggable: 'false' }), h(CropLayer, { m, k, r: cropRect(m) })),
    h(ScaleRows, { m }),
    h('div', { class: 'row wrap' }, h(Btn, { small: true, icon: 'crop', on: () => edit('crop') }, T('裁切…')), h(Btn, { small: true, icon: 'ruler', on: () => edit('measure') }, T('量比例尺…')),
      h(Btn, { small: true, icon: 'pen', on: () => edit('marks'), tip: T('在照片上標出點掃描、線掃描、面掃描的位置，以及物相、裂紋、分界線和層厚。') }, n ? T('標註（{0}）…', n) : T('標註…'))),
    h('label', { class: 'row', title: T('寫在照片右上角（面掃的元素名、訊號種類）；顏色自動用照片裡最鮮豔的顏色') }, h('span', { class: 'dim' }, T('角落文字')), h(Field, { v: choice('tag'), on: v => setOption('tag', v || null), prompt: T('例如 Ni、HAADF'), c: 'grow' })),
    m.scan_h && h('small', null, T('已排除下方的資訊列（第 {0} 列以下）。', m.scan_h)));
}
export const PhotoHead = ({ add }) => h('div', { class: 'row' }, h('b', { class: 'grow' }, spec().photo.title), h(Btn, { small: true, on: () => pickImage(add) }, T('換一張…')), h(IBtn, { icon: 'xc', on: removePhoto, tip: T('移除照片') }));

function ScaleRows({ m }) {
  const src = scaleSource(), s = pixelScale(), [name, setName] = useState(null), ref = refMM(), saved = Object.entries(setting('instruments', {})).sort((a, b) => (a[0] < b[0] ? -1 : 1));
  const setRef = v => { setOption('ref_mm', v); saveSetting('lastRefMM', v); };
  const scale = s && T('每像素 {0} nm，視野寬 {1} μm', g(s.nm, 3), g(s.nm * m.w / 1e3, 3));
  const note = src === 'mag' ? (s ? T('{0}。倍率換算可能有誤差，資訊列有視野寬（HFW）時建議改用視野寬。', scale) : T('輸入放大倍率就會算出比例（照右邊選的儀器換算）。'))
    : src === 'hfw' ? (s ? T('{0}。視野寬是整張照片（資訊列以上）的寬。', scale) : T('輸入整張照片的寬（資訊列以上），資訊列上常寫成 HFW。'))
      : src === 'measure' ? (s ? T('用照片上原本的比例尺量出來的；要重新量請按「量比例尺…」。') : T('按「量比例尺…」，把線拖到照片上原本的比例尺上，輸入它的長度。')) : T('比例讀自照片檔裡的資訊（{0}）。', (s && s.source) || T('照片資訊'));
  const here = () => {
    const mag = pos('mag');
    if (!mag) return say(T('先輸入這張照片的倍率，再用「手動量測」或「視野寬」定好比例，然後校正'));
    const nm = pos('nm') || (pos('hfw_um') && pos('hfw_um') * 1e3 / m.w) || m.nm;
    if (!nm) return say(T('這張照片還沒有已知的比例：先量比例尺或打視野寬'));
    const r = Math.round(nm * mag * m.w / 1e6 * 1e4) / 1e4;
    setRef(r); setOption('scale_src', 'mag'); setName('');
    say(T('這台儀器 1× 的視野寬是 {0} mm，取個名字存起來就能重複使用', g(r, 4)));
  };
  const store = () => { saveSetting('instruments', { ...setting('instruments', {}), [name.trim()]: refMM() }); say(T('已存成儀器「{0}」', name)); setName(null); };
  const inst = saved.find(e => Math.abs(e[1] - ref) < 1e-6), items = [m.nm && ['meta', T('照片資訊')], ['mag', T('倍率')], ['hfw', T('視野寬')], ['measure', T('手動量測')]].filter(Boolean);
  return h('div', { class: 'scale' },
    h(Seg, { v: src, items, on: v => setOption('scale_src', v), full: true, c: L.lang === 'en' && 'grid2', tip: T('比例的來源：照片檔裡的資訊、放大倍率、視野寬，或量照片上原本的比例尺') }),
    h('div', { class: 'row srow' }, src === 'mag' ? [h(NumField, { v: opt('mag'), on: v => setOption('mag', v), prompt: T('例如 5000'), w: 84 }), h('span', null, '×'), h('span', { class: 'grow' }),
      h(Btn, { small: true, plain: true, tip: T('倍率要照哪台儀器換算（1× 時的視野寬）'), on: e => menuAt(e, [{ t: T('SEM 標準（1× 視野寬 127 mm）'), on: () => setRef(127), check: Math.abs(ref - 127) < 1e-6 }, saved.length && { head: T('我的儀器') },
        ...saved.map(([k, v]) => ({ t: `${k}（${g(v, 4)} mm）`, on: () => setRef(v), check: Math.abs(ref - v) < 1e-6 })), null, { t: T('用這張照片校正儀器…'), on: here, tip: T('這張照片的比例已經知道（量過、或打了視野寬）又知道倍率時：算出這台儀器 1× 的視野寬，存起來以後用') }], 'right') },
      inst ? inst[0] : Math.abs(ref - 127) < 1e-6 ? T('SEM 標準') : T('自訂'), h(Icon, { n: 'down', s: 10 }))]
      : src === 'hfw' ? [h(NumField, { v: opt('hfw_um'), on: v => setOption('hfw_um', v), prompt: 'HFW', w: 84 }), h('span', { class: 'dim' }, 'μm')]
        : s ? [h(Icon, { n: 'ruler' }), h('span', { class: 'dim' }, scale)] : [h(Icon, { n: 'warn', c: 'orange' }), h('span', { class: 'orange' }, T('還沒有比例'))]),
    h('small', { class: 'hint2' }, note),
    name !== null && h('div', { class: 'row' }, h(Field, { v: name, on: setName, prompt: T('儀器名稱（例如 SU8010）'), c: 'grow', autofocus: true }), h(Btn, { small: true, on: store, disabled: !name.trim() }, T('存')), h(Btn, { small: true, on: () => setName(null) }, T('取消'))));
}

// ── 畫布上的調整：裁切、量比例尺、標註 ──
export const segDist = (p, a, b) => { const dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy, t = l ? clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / l, 0, 1) : 0; return Math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy); };
/** 照片放到畫面中間、放得下的最大尺寸；children(k 縮放, 滑鼠位置→照片像素) */
export function PhotoStage({ p, w, h: ph, down, children, cursor, onmove }) {
  const ref = useRef(null), [W, H] = useSize(ref), k = W ? Math.min((W - 8) / w, (H - 8) / ph) : 0;
  const at = e => { const r = e.currentTarget.getBoundingClientRect(); return { x: (e.clientX - r.left) / k, y: (e.clientY - r.top) / k }; };
  return h('div', { ref, class: 'stage' }, k > 0 && h('div', { class: 'pic', style: { width: w * k + 'px', height: ph * k + 'px', cursor: cursor || 'default' }, onpointerdown: e => down && down(e, at, k), onpointermove: onmove && (e => onmove(at(e), k)) },
    h('img', { src: p.url, draggable: 'false' }), [].concat(children)[0](k)));
}
export function MicroEditor() {
  const m = meta(), p = photo(), box = useRef(null), mode = S.microMode;
  const [crop, setCropNow] = useState(null), [line, setLine] = useState(null), [len, setLen] = useState(''), [unit, setUnit] = useState('μm');
  const reset = () => {
    const m = meta();
    if (!m) return;
    const y = m.bar ? Math.floor(m.bar[1] + m.bar[3] / 2) : (m.scan_h || m.h) * 0.9, a = { x: m.bar ? m.bar[0] : m.w * 0.6, y }, b = { x: m.bar ? m.bar[2] : m.w * 0.9, y }, s = pixelScale();
    setLine([a, b]);
    if (s) { const n = s.nm * (b.x - a.x), u = n >= 1e6 ? 'mm' : n >= 1e3 ? 'μm' : 'nm'; setUnit(u); setLen(g(n / { mm: 1e6, μm: 1e3, nm: 1 }[u], 3)); }
  };
  useEffect(() => { if (m) { reset(); loadMarks(); box.current.focus(); } }, [photoPath(), !!m]);
  useEffect(() => () => closeMarks(), []);
  if (!m || !p || !p.w) return h('div', { class: 'editor', ref: box, tabindex: 0 }, h('div', { class: 'stage center' }, h(Spin, { s: 24 })));
  const r = crop || cropRect(m), focus = () => box.current && box.current.focus();
  const cropDown = (e, at, k) => {
    const s = at(e), o = r, fixed = pos('crop_fw') || pos('crop_mag'), c = [0, 1, 2, 3].findIndex(i => Math.hypot(o.x + (i % 2 ? o.w : 0) - s.x, o.y + (i > 1 ? o.h : 0) - s.y) < 14 / k);
    const corner = !fixed && c >= 0, inside = s.x >= o.x && s.x <= o.x + o.w && s.y >= o.y && s.y <= o.y + o.h;
    if (!corner && !inside) return;
    let n = o;
    drag(e, { move: v => {
      const rr = v.currentTarget.getBoundingClientRect(), q = { x: (v.clientX - rr.left) / k, y: (v.clientY - rr.top) / k };
      if (!corner) n = { ...o, x: clamp(o.x + q.x - s.x, 0, m.w - o.w), y: clamp(o.y + q.y - s.y, 0, m.h - o.h) }; else {          // 對角固定，拉的這個角跟著手；選了比例就照比例
        const fx = c % 2 ? o.x : o.x + o.w, fy = c > 1 ? o.y : o.y + o.h, want = aspect();
        let w = Math.max(32, Math.abs(q.x - fx)), k2 = Math.max(32, Math.abs(q.y - fy));
        const mw = c % 2 ? m.w - fx : fx, mh = c > 1 ? m.h - fy : fy;
        if (want) { if (k2 / w > want) k2 = w * want; else w = k2 / want; const f = Math.min(1, mw / w, mh / k2); w *= f; k2 *= f; } else { w = Math.min(w, mw); k2 = Math.min(k2, mh); }
        n = { x: c % 2 ? fx : fx - w, y: c > 1 ? fy : fy - k2, w, h: k2 };
      }
      setCropNow(n);
    }, end: () => { if (n !== o) setCrop(n, m); setCropNow(null); focus(); } });
  };
  const lineDown = (e, at, k) => {
    const s = at(e), [a, b] = line, d = q => Math.hypot(q.x - s.x, q.y - s.y), g0 = d(a) < 12 / k ? 0 : d(b) < 12 / k ? 1 : segDist(s, a, b) < 8 / k ? 2 : 3;
    const flat = (q, f) => (Math.abs(q.y - f.y) < 6 / k ? { x: q.x, y: f.y } : q);
    drag(e, { min: g0 === 3 ? 3 : 0, move: v => {
      const rr = v.currentTarget.getBoundingClientRect(), q = { x: (v.clientX - rr.left) / k, y: (v.clientY - rr.top) / k }, dx = q.x - s.x, dy = q.y - s.y;
      setLine(g0 === 0 ? [flat(q, b), b] : g0 === 1 ? [a, flat(q, a)] : g0 === 2 ? [{ x: a.x + dx, y: a.y + dy }, { x: b.x + dx, y: b.y + dy }] : [s, flat(q, s)]);
    }, end: focus });
  };
  const apply = () => {
    const v = num(len), px = Math.hypot(line[1].x - line[0].x, line[1].y - line[0].y);
    if (!(v > 0) || px <= 2) return;
    const nm = v * { mm: 1e6, μm: 1e3, nm: 1 }[unit] / px;
    setOptions({ nm: Math.round(nm * 1e4) / 1e4, scale_src: 'measure' });
    say(T('每像素 {0} nm', g(nm, 3)));
  };
  /** 打了倍率：框改成那個大小（高照比例或原本的比例），以目前框的中心為準 */
  const setMag = v => {
    setOptions({ crop_mag: v, crop_fw: null });
    const s = pixelScale(), own = photoMag(m);
    if (!v || (!own && !s)) return;
    const px = own ? m.w * own / v : refMM() * 1e6 / (v * s.nm), c = content(m), aw = c[2] - c[0], ah = c[3] - c[1], w = Math.min(aw, px), k = Math.min(ah, w * (aspect() || r.h / r.w));
    setCrop({ x: clamp(r.x + r.w / 2 - w / 2, c[0], c[2] - w), y: clamp(r.y + r.h / 2 - k / 2, c[1], c[3] - k), w, h: k }, m);
    if (px > aw) say(T('照片本身的倍率就比這個高：已經用整個寬度'));
  };
  const key = e => {
    if (e.target !== e.currentTarget && /INPUT|SELECT/.test(e.target.tagName) || e.target.isContentEditable) return;
    if (mode === 'marks') { if (markKey(e, m)) { e.preventDefault(); e.stopPropagation(); } return; }
    if (e.key === 'Escape') { e.stopPropagation(); S.photoEditing = false; return emit(); }
    const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key], n = e.shiftKey ? 10 : 1;
    if (!d || mode !== 'crop') return;
    e.preventDefault();
    const c = cropRect(m);
    setCrop({ ...c, x: clamp(c.x + d[0] * n, 0, m.w - c.w), y: clamp(c.y + d[1] * n, 0, m.h - c.h) }, m, true);
  };
  const s = pixelScale(), own = photoMag(m);
  return h('div', { class: 'editor', ref: box, tabindex: 0, onkeydown: key },
    h(PhotoStage, { p, w: m.w, h: m.h, cursor: mode === 'marks' && mk.tool !== 'select' ? 'crosshair' : 'default', down: (e, at, k) => { focus(); e.preventDefault(); mode === 'crop' ? cropDown(e, at, k) : mode === 'measure' ? line && lineDown(e, at, k) : markDrag(e, at, k, m, focus); } },
      k => (mode === 'crop' ? h(CropLayer, { m, k, r, handles: true }) : mode === 'measure' ? h(CropLayer, { m, k, line, label: line && T('{0} 像素', Math.round(Math.hypot(line[1].x - line[0].x, line[1].y - line[0].y))) }) : h(MarkLayer, { m, k, nm: s && s.nm }))),
    h('div', { class: 'tools' },
      h('div', { class: 'row' }, h(Seg, { v: mode, items: [['crop', T('裁切')], ['measure', T('量比例尺')], ['marks', T('標註')]], on: v => { if (mode === 'marks') closeMarks(); S.microMode = v; emit(); } }), h('span', { class: 'grow' }), h(Btn, { main: true, on: () => { S.photoEditing = false; emit(); } }, T('完成'))),
      h('div', { class: 'modes' }, mode === 'crop' ? [h('div', { class: 'row wrap' }, h('span', { class: 'dim' }, T('比例')), h(Sel, { v: choice('aspect_ratio'), items: aspects(), on: v => setOptions({ aspect_ratio: v, crop: null }), tip: T('原始比例或從中間裁成指定比例') }),
        h('span', { class: 'row', title: T('打想要的倍率（例如從 500× 的照片裁出 1000× 的一塊）：框就固定成那個大小，拖它選位置。比例是打倍率來的就完全準；其他照目前選的儀器換算') }, h('span', { class: 'dim' }, T('裁成')), h(NumField, { v: opt('crop_mag'), on: setMag, prompt: T('自由'), w: 64 }), h('span', { class: 'dim' }, '×')),
        s && h('span', { class: 'dim mono' }, (own ? T('原圖 {0}×　', Math.round(own)) : '') + T('視野寬 {0}', lengthText(+(s.nm * r.w).toPrecision(4))))),
      r.w < 600 && h('div', { class: 'row orange' }, h(Icon, { n: 'warn' }), T('裁切範圍只有 {0} 像素寬，印出來可能不夠清楚', Math.round(r.w)))]
        : mode === 'measure' ? h('div', { class: 'row' }, h(Field, { v: len, on: setLen, prompt: T('長度'), w: 64, number: true, onEnter: apply }), h(Sel, { v: unit, items: [['nm', 'nm'], ['μm', 'μm'], ['mm', 'mm']], on: setUnit }), h(Btn, { on: apply, disabled: !(num(len) > 0) }, T('套用')),
          h(Btn, { on: () => { setOptions({ nm: null, scale_src: null }); calibrate().then(reset); }, tip: T('不用自己量的：重新讀照片資訊、照片上原本的比例尺') }, T('自動讀'))) : h(MarkTools, { m, focus })),
      h('small', { class: 'hint2' }, mode === 'crop' ? T('拖動框來移動，拖四個角改大小；比例尺會自動跟著新的範圍') : mode === 'marks' ? mk.hint() : T('把線拖到照片上原本的比例尺上，輸入它的長度，再按「套用」'))));
}
/** 標註「從線掃圖帶入」：那張線掃圖的掃描線（照片寬高的比例） */
export async function scanFrom(d) {
  const x = await getDoc(d.f), v = x && x.options.scan;
  if (!Array.isArray(v) || v.length < 4) { say(T('那張線掃圖還沒有掃描線')); return null; }
  const a = photoName(photoPath()), b = photoName(x.options.photo);
  say(a === b ? T('已帶入「{0}」的掃描線', d.name) : T('已帶入掃描線；不過那張線掃圖用的是另一張照片（{0}），位置可能要再拖一下', b));
  return v.slice(0, 4);
}

// ── 成品圖上點比例尺、點照片 ──
export const styles = () => [['classic', T('經典：字在線上方')], ['side', T('字在旁邊')], ['box', T('底框：半透明圓角底')], ['ticks', T('端點刻度')], ['outline', T('描邊：白線白字加細黑邊，照片很花也看得清楚')]];
export function StylePicker() {
  const cur = choice('sb_style');
  return h('div', { class: 'sbs' }, styles().map(([id, name]) => {
    const w = 25, x = id === 'side' ? 20 : 12.5, y = id === 'side' ? 15 : 20, t = id === 'side' ? [7, 14.5] : [20, 14], o = id === 'outline' ? { stroke: '#000', 'stroke-width': 1.4, 'paint-order': 'stroke' } : {};
    return h('button', { key: id, class: cur === id ? 'on' : '', title: name, 'aria-label': name, onclick: () => setOption('sb_style', id) }, h('svg', { viewBox: '0 0 50 30' }, id === 'box' && h('rect', { x: x - 4, y: 7, width: w + 8, height: 18, rx: 3, fill: 'rgba(0,0,0,.6)' }),
      h('rect', { x, y, width: w, height: id === 'outline' ? 3 : 2.5, fill: '#fff', ...o }), id === 'ticks' && h('path', { d: `M${x + .5} ${y - 3}v8.5M${x + w - .5} ${y - 3}v8.5`, stroke: '#fff' }), h('rect', { x: t[0], y: t[1], width: 10, height: 3, rx: 1, fill: '#fff', ...o })));
  }));
}
export const CardHead = ({ t, done }) => h('div', { class: 'row' }, h('b', { class: 'grow' }, t), h(IBtn, { icon: 'x', s: 12, on: done, tip: T('關閉') }));
export const POS = () => [['upper left', T('左上')], ['upper right', T('右上')], ['lower left', T('左下')], ['lower right', T('右下')]];
export function ScaleBarCard({ done }) {
  const own = num(opt('sb_nm')), cur = own || autoBar() || 1000, i = Math.max(0, NICE.findIndex(v => v >= cur * 0.999)), to = d => setOption('sb_nm', NICE[clamp(i + d, 0, NICE.length - 1)]);
  return h('div', { class: 'card' }, h(CardHead, { t: T('比例尺'), done }),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('長度')), h(Btn, { small: true, icon: 'minus', disabled: !i, on: () => to(-1) }), h('span', { class: 'mono len' }, lengthText(cur)), h(Btn, { small: true, icon: 'plus', on: () => to(1) }), own && h(Btn, { small: true, on: () => setOption('sb_nm', null), tip: T('回到自動：約照片寬的 1/5') }, T('自動'))),
    h('div', null, h('div', { class: 'lab' }, T('樣式')), h(StylePicker)),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('顏色')), h(Seg, { v: choice('sb_color'), items: [['auto', T('自動')], ['white', T('白')], ['black', T('黑')]], on: v => setOption('sb_color', v) })),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('位置')), h('div', { class: 'corners' }, POS().map(([id, t]) => h('button', { key: id, title: t, class: choice('sb_pos') === id ? 'on' : '', onclick: () => setOption('sb_pos', id) })))),
    h('div', { class: 'row' }, T('寫長度'), h(Switch, { v: optOr('sb_label') !== false, on: v => setOption('sb_label', v) }), h('span', { class: 'grow' }), h('span', { title: T('照片太花、比例尺看不清楚時襯一塊半透明的底') }, T('底框')), h(Switch, { v: optOr('sb_box') === true, on: v => setOption('sb_box', v) })));
}
export function MicroCard({ done }) {
  const s = pixelScale(), go = mode => () => { done(); edit(mode); };
  return h('div', { class: 'card wide' }, h(CardHead, { t: T('照片'), done }), s && h('div', { class: 'row dim' }, h(Icon, { n: 'ruler' }), T('每像素 {0} nm（{1}）', g(s.nm, 3), s.source)),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('比例')), h(Sel, { v: choice('aspect_ratio'), items: aspects(), on: v => setOptions({ aspect_ratio: v, crop: null }) })),
    h('div', { class: 'row wrap' }, h(Btn, { icon: 'crop', on: go('crop') }, T('裁切…')), h(Btn, { icon: 'ruler', on: go('measure') }, T('量比例尺…')), h(Btn, { icon: 'pen', on: go('marks') }, T('標註…'))));
}
