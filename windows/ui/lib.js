// Pearlite（Windows 版）介面的底層：一個很小的畫面更新工具（用法像 React，不用另外下載套件）、
// 翻譯、和後端／外殼程式溝通、共用的小元件和圖示。

// ── 畫面：h(標籤或元件, 屬性, …內容) ─────────────────────────────────────
export function h(type, props, ...kids) {
  props = props || {};
  if (typeof type === 'function') return { type, props: { ...props, children: kids }, key: props.key };
  return { type, props, key: props.key, kids: flat(kids, []) };
}
function flat(list, out) {
  for (const k of list) {
    if (Array.isArray(k)) flat(k, out);
    else if (k == null || k === false || k === true) out.push({ type: '#', text: '' });
    else out.push(typeof k === 'object' ? k : { type: '#', text: String(k) });
  }
  return out;
}
const one = v => flat([v], [])[0];
const same = (a, b) => a.type === b.type && a.key === b.key;
const domOf = v => (typeof v.type === 'function' ? domOf(v.c.child) : v.dom);

let cur = null, hi = 0;
const effects = [];
function run(c) {
  const prev = [cur, hi];
  cur = c; hi = 0; dirty.delete(c);
  try { return one(c.v.type(c.v.props)); } catch (e) {
    console.error(e);
    return h('div', { class: 'crash' }, String(e));
  } finally { [cur, hi] = prev; }
}
function mount(v, svg) {
  if (v.type === '#') return (v.dom = document.createTextNode(v.text));
  if (typeof v.type === 'function') {
    const c = (v.c = { hooks: [], v, svg });
    c.child = run(c);
    return mount(c.child, svg);
  }
  svg = svg || v.type === 'svg';
  const el = (v.dom = svg ? document.createElementNS('http://www.w3.org/2000/svg', v.type) : document.createElement(v.type));
  if (v.props.html !== undefined) el.innerHTML = v.props.html;
  else for (const k of v.kids) el.append(mount(k, svg));
  setProps(el, {}, v.props);
  return el;
}
function unmount(v) {
  if (typeof v.type === 'function') {
    v.c.dead = true; dirty.delete(v.c);
    for (const k of v.c.hooks) if (k && k.off) k.off();
    unmount(v.c.child);
  } else if (v.type !== '#') {
    if (v.props.ref) setRef(v.props.ref, null);
    for (const k of v.kids) unmount(k);
  }
}
function patch(o, n, svg) {
  if (!same(o, n)) {
    const old = domOf(o), d = mount(n, svg);
    old.parentNode.replaceChild(d, old);
    unmount(o);
    return;
  }
  if (n.type === '#') {
    n.dom = o.dom;
    if (o.text !== n.text) n.dom.data = n.text;
  } else if (typeof n.type === 'function') {
    const c = (n.c = o.c);
    c.v = n;
    const r = run(c), before = c.child;
    c.child = r;
    patch(before, r, c.svg);
  } else {
    const el = (n.dom = o.dom);
    svg = svg || n.type === 'svg';
    if (n.props.html !== undefined) { if (o.props.html !== n.props.html) el.innerHTML = n.props.html; }
    else kidsPatch(el, o.kids, n.kids, svg);
    setProps(el, o.props, n.props);
  }
}
function kidsPatch(el, a, b, svg) {
  const keyed = new Map(), rest = [];
  for (const o of a) o.key != null ? keyed.set(o.key, o) : rest.push(o);
  let ri = 0;
  const used = new Set();
  const from = b.map(n => {
    const o = n.key != null ? keyed.get(n.key) : rest[ri++];
    if (!o || used.has(o) || !same(o, n)) return null;
    used.add(o);
    return o;
  });
  for (const o of a) if (!used.has(o)) { domOf(o).remove(); unmount(o); }
  let at = el.firstChild;
  b.forEach((n, i) => {
    let d;
    if (from[i]) {
      const was = domOf(from[i]);
      patch(from[i], n, svg);
      d = domOf(n);
      if (was === at && d !== was) at = d;
    } else d = mount(n, svg);
    if (d === at) at = at.nextSibling; else el.insertBefore(d, at);
  });
}
const setRef = (r, el) => (typeof r === 'function' ? r(el) : (r.current = el));
function setProps(el, o, n) {
  for (const k in o) if (!(k in n)) setProp(el, k, undefined, o[k]);
  for (const k in n) if (k !== 'value' && k !== 'checked') setProp(el, k, n[k], o[k]);
  if ('value' in n && el.value !== String(n.value ?? '')) el.value = n.value ?? '';
  if ('checked' in n && el.checked !== !!n.checked) el.checked = !!n.checked;
}
function setProp(el, k, v, old) {
  if (k === 'key' || k === 'html' || k === 'value' || k === 'checked') return;
  if (k === 'ref') { if (v !== old) { if (old) setRef(old, null); if (v) setRef(v, el); } return; }
  if (k === 'autofocus') { if (v && !old) effects.push(() => { el.focus(); if (v === 'all' && el.select) el.select(); }); return; }
  if (k.startsWith('on')) {
    const t = k.slice(2);
    el._h = el._h || {};
    if (!(t in el._h)) el.addEventListener(t, e => el._h[t] && el._h[t](e), { passive: false });
    el._h[t] = v;
    return;
  }
  if (k === 'style' && typeof v === 'object' && v) {
    const was = typeof old === 'object' && old ? old : {};
    for (const s in was) if (!(s in v)) s.startsWith('--') ? el.style.removeProperty(s) : (el.style[s] = '');
    for (const s in v) if (v[s] !== was[s]) s.startsWith('--') ? el.style.setProperty(s, v[s]) : (el.style[s] = v[s] ?? '');
    return;
  }
  if (v === old) return;
  if (v == null || v === false) el.removeAttribute(k === 'class' ? 'class' : k);
  else el.setAttribute(k, v === true ? '' : v);
}

// ── 狀態、副作用 ──
const dirty = new Set();
let queued = false, root = null;
function schedule(c) {
  if (c.dead) return;
  dirty.add(c);
  if (!queued) { queued = true; queueMicrotask(flush); }
}
function flush() {
  queued = false;
  if (root && dirty.has(root)) { dirty.delete(root); rerender(root); }
  for (const c of [...dirty]) if (dirty.has(c) && !c.dead) { dirty.delete(c); rerender(c); }
  commit();
}
function rerender(c) { const o = c.child, r = run(c); c.child = r; patch(o, r, c.svg); }
function commit() { while (effects.length) effects.shift()(); }
function hook(make) { const c = cur, i = hi++; return c.hooks[i] || (c.hooks[i] = make(c)); }
export function useState(init) {
  const s = hook(c => {
    const s = { v: typeof init === 'function' ? init() : init };
    s.set = x => { const n = typeof x === 'function' ? x(s.v) : x; if (!Object.is(n, s.v)) { s.v = n; schedule(c); } };
    return s;
  });
  return [s.v, s.set];
}
export const useRef = v => hook(() => ({ current: v }));
export function useEffect(f, deps) {
  const s = hook(() => ({}));
  if (s.deps && deps && deps.length === s.deps.length && deps.every((d, i) => Object.is(d, s.deps[i]))) return;
  s.deps = deps || [];
  if (!deps) s.deps = null;
  effects.push(() => { if (s.off) s.off(); s.off = f() || null; });
}
export function useMemo(f, deps) {
  const s = hook(() => ({}));
  if (!s.deps || !deps.every((d, i) => Object.is(d, s.deps[i]))) { s.v = f(); s.deps = deps; }
  return s.v;
}
export function start(App, el) {
  const v = h(App, {});
  el.replaceChildren(mount(v, false));
  root = v.c;
  commit();
}
/** 狀態變了：整個畫面照新的狀態更新 */
export const emit = () => root && schedule(root);

// ── 翻譯：T('已加入「{0}」', 名字) ─────────────────────────────────────────
let table = {};
export const L = { lang: 'zh-Hant', comma: '、', semi: '；' };
export function setLang(lang, t) {
  table = t; L.lang = lang;
  if (lang === 'en') { L.comma = ', '; L.semi = '; '; }
}
export const tr = s => table[s] ?? (table[s.trim()] !== undefined ? table[s.trim()] + (s.endsWith(' ') ? ' ' : '') : s);
export function T(s, ...args) {
  const t = tr(s);
  return args.length ? t.replace(/\{(\d+)(?:\|([^|}]*)\|([^}]*))?\}/g, (m, i, a, b) =>
    i >= args.length ? m : a !== undefined ? (String(args[i]) === '1' ? a : b) : String(args[i])) : t;
}

// ── 後端（Python）──────────────────────────────────────────────────
export class Fail extends Error { constructor(m, detail) { super(m); this.detail = detail; } }
export async function api(cmd, args = {}) {
  let r;
  try {
    r = await (await fetch('/api', { method: 'POST', body: JSON.stringify({ cmd, ...args }) })).json();
  } catch { throw new Fail(T('繪圖還沒準備好，請稍候再試一次；一直這樣的話請重新開啟 Pearlite。')); }
  if (!r.ok) throw new Fail(r.error || T('畫圖時發生問題，請再試一次。'), r.detail);
  return r;
}
export async function upload(blob, name) {
  return (await (await fetch('/upload?name=' + encodeURIComponent(name), { method: 'POST', body: blob })).json()).path;
}
export const imgURL = (p, w) => p && `/img?p=${encodeURIComponent(p)}${w ? '&w=' + w : ''}`;
export const outURL = p => p && `/out?p=${encodeURIComponent(p)}`;

// ── 外殼程式（選檔案、剪貼簿、截圖、Windows 的文字辨識）─────────────────────────
const wv = window.chrome && window.chrome.webview;
export const hosted = !!wv;
const waits = new Map(), hostEvents = {};
let hostID = 0;
if (wv) wv.addEventListener('message', e => {
  const m = e.data;
  if (m.event) { hostEvents[m.event] && hostEvents[m.event](m); return; }
  const w = waits.get(m.id);
  waits.delete(m.id);
  if (w) m.error ? w[1](new Fail(m.error)) : w[0](m.result);
});
export const onHost = (name, f) => (hostEvents[name] = f);
/** 請外殼做一件事，回傳結果（取消＝null）。在一般瀏覽器裡開發時用網頁自己的功能代替 */
export function host(op, args = {}, files) {
  if (!wv) return devHost(op, args);
  const id = ++hostID;
  return new Promise((ok, no) => {
    waits.set(id, [ok, no]);
    const m = { id, op, ...args };
    files ? wv.postMessageWithAdditionalObjects(m, files) : wv.postMessage(m);
  });
}
async function devHost(op, a) {
  if (window.devHost && op in window.devHost) return window.devHost[op](a);
  if (op === 'openFile') return new Promise(ok => {
    const i = document.createElement('input');
    i.type = 'file';
    i.onchange = async () => ok(i.files[0] ? await upload(i.files[0], i.files[0].name) : null);
    i.oncancel = () => ok(null);
    i.click();
  });
  if (op === 'clipText') return navigator.clipboard.readText().catch(() => '');
  if (op === 'paths') return Promise.all(a.files.map(f => upload(f, f.name)));
  return null;
}
export async function copyText(s) {
  if (hosted) return host('setClipText', { text: s });
  return navigator.clipboard.writeText(s).catch(() => {});
}

// ── 小工具 ──────────────────────────────────────────────────────────
export const clamp = (v, a, b) => Math.min(Math.max(v, a), b);
export const cx = (...a) => a.filter(Boolean).join(' ');
/** 和 Swift 的 %g 一樣：最多 n 位有效數字、不留多餘的 0 */
export function g(v, n = 6) {
  if (!isFinite(v)) return String(v);
  if (v === 0) return '0';
  const e = Math.floor(Math.log10(Math.abs(v)));
  const s = e < -5 || e >= n ? v.toExponential(n - 1).replace(/\.?0+e/, 'e').replace(/e([+-])(\d)$/, 'e$10$2') : v.toPrecision(n);
  return s.includes('e') ? s : s.includes('.') ? s.replace(/\.?0+$/, '') : s;
}
export const num = s => { const t = String(s ?? '').trim(); return t !== '' && isFinite(+t) ? +t : null; };
export const eq = (a, b) => a === b || JSON.stringify(sorted(a)) === JSON.stringify(sorted(b));
const sorted = x => Array.isArray(x) ? x.map(sorted) : x && typeof x === 'object'
  ? Object.fromEntries(Object.keys(x).sort().map(k => [k, sorted(x[k])])) : x;
export const clone = x => (x === undefined ? undefined : JSON.parse(JSON.stringify(x)));
export const mac = /Mac/.test(navigator.platform);
export const cmdKey = e => (mac ? e.metaKey : e.ctrlKey);

/** 拖動：按下後跟著游標走，放開才結束（移動不到 min 像素＝點一下） */
export function drag(e, { move, end, min = 0, cursor }) {
  if (e.button !== 0) return;
  const el = e.currentTarget, x0 = e.clientX, y0 = e.clientY;
  let on = min === 0;
  try { el.setPointerCapture(e.pointerId); } catch { /* 自動測試送的事件沒有真的游標 */ }
  const mv = v => {
    if (!on && Math.hypot(v.clientX - x0, v.clientY - y0) < min) return;
    if (!on) { on = true; }
    if (cursor) el.style.cursor = cursor;
    move && move(v, v.clientX - x0, v.clientY - y0);
  };
  const up = v => {
    el.removeEventListener('pointermove', mv); el.removeEventListener('pointerup', up); el.removeEventListener('pointercancel', up);
    if (cursor) el.style.cursor = '';
    end && end(v, on, v.clientX - x0, v.clientY - y0);
  };
  el.addEventListener('pointermove', mv); el.addEventListener('pointerup', up); el.addEventListener('pointercancel', up);
}

// ── 圖示（16×16，線寬一致）──────────────────────────────────────────────
const P = {
  plus: 'M8 3v10M3 8h10', minus: 'M3 8h10', x: 'M4 4l8 8M12 4l-8 8', check: 'M3 8.5l3.2 3.2L13 4.8',
  minusc: 'M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zM5.3 8h5.4', xc: 'M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zM6 6l4 4M10 6l-4 4',
  left: 'M10 3L5 8l5 5', right: 'M6 3l5 5-5 5', down: 'M3 6l5 5 5-5', right2: 'M4 3.5L8.5 8 4 12.5M8.5 3.5L13 8l-4.5 4.5', left2: 'M12 3.5L7.5 8l4.5 4.5M7.5 3.5L3 8l4.5 4.5',
  folder: 'M2 4.5A1 1 0 0 1 3 3.5h3.2l1.5 1.7H13a1 1 0 0 1 1 1v5.8a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1z',
  photo: 'M2.5 3.5h11a.8.8 0 0 1 .8.8v7.4a.8.8 0 0 1-.8.8h-11a.8.8 0 0 1-.8-.8V4.3a.8.8 0 0 1 .8-.8zM2 11l3.5-3.4 2.7 2.5 2-1.8L14 11.5M10.7 6.1h.01',
  crop: 'M4.5 1.5v10h10M1.5 4.5h10v10', ruler: 'M1.5 10.5l9-9 4 4-9 9zM4 8l1.5 1.5M6 6l2 2M8 4l1.5 1.5', pen: 'M2.5 13.5l.8-3.2L11 2.6l2.4 2.4-7.7 7.7zM9.5 4.1l2.4 2.4',
  trash: 'M3 4.5h10M6 4.5V3h4v1.5M4.2 4.5l.6 8.5h6.4l.6-8.5M6.7 7v3.5M9.3 7v3.5',
  doc: 'M4 2h5l3.5 3.5V14H4zM9 2v3.5h3.5M6 8.5h4.5M6 11h4.5', books: 'M2.5 3h3v10.5h-3zM5.5 3h3v10.5h-3zM9.3 4l2.7-.7 2 9.6-2.7.7z',
  stack: 'M3 6.5h10v7H3zM4.2 4.5h7.6M5.4 2.5h5.2', search: 'M7 2.5a4.5 4.5 0 1 0 0 9 4.5 4.5 0 0 0 0-9zM10.3 10.3L14 14',
  gear: 'M8 5.7a2.3 2.3 0 1 0 0 4.6 2.3 2.3 0 0 0 0-4.6zM8 1.7v1.8M8 12.5v1.8M1.7 8h1.8M12.5 8h1.8M3.5 3.5l1.3 1.3M11.2 11.2l1.3 1.3M12.5 3.5l-1.3 1.3M4.8 11.2l-1.3 1.3',
  save: 'M8 2v8M4.8 7L8 10.2 11.2 7M2.5 11.5V14h11v-2.5', share: 'M8 10.5v-8M4.8 5.2L8 2l3.2 3.2M2.5 9.5V14h11V9.5', panel: 'M2 3h12v10H2zM10 3v10',
  open: 'M6 3H3v10h10v-3M9 3h4v4M13 3L7.5 8.5', copy: 'M5.5 5.5h8v8h-8zM10.5 5.5v-3h-8v8h3', table: 'M2 3h12v10H2zM2 6.5h12M2 9.8h12M6.5 3v10',
  warn: 'M8 2.2l6.3 11.3H1.7zM8 6.5v3.2M8 11.6h.01', undo: 'M5.5 3L2.5 6l3 3M2.5 6h7a3.7 3.7 0 0 1 0 7.5H6', redo2: 'M13 8a5 5 0 1 1-1.5-3.6M13.2 2.5v2.8h-2.8',
  grid: 'M2.5 2.5h4.5v4.5H2.5zM9 2.5h4.5v4.5H9zM2.5 9h4.5v4.5H2.5zM9 9h4.5v4.5H9z', list: 'M5.5 4H14M5.5 8H14M5.5 12H14M2.3 4h.01M2.3 8h.01M2.3 12h.01',
  clock: 'M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zM8 4.8V8l2.3 1.5', dots: 'M3.5 8h.01M8 8h.01M12.5 8h.01', wave: 'M1.5 8h2.7l1.6-4.5 3 9L10.5 8h4', chart: 'M2.5 2v11.5H14M4.5 10.5l3-3.5 2.2 1.8L13 4.5',
  sup: '', move: 'M8 2v12M2 8h12M6 4l2-2 2 2M6 12l2 2 2-2M4 6L2 8l2 2M12 6l2 2-2 2', box: 'M2.5 3.5h11v9h-11z', dash: 'M2.5 5V2.5H5M7 2.5h2M11 2.5h2.5V5M13.5 7v2M13.5 11v2.5H11M9 13.5H7M5 13.5H2.5V11M2.5 9V7',
  cursor: 'M4 2l8.5 6-3.8.8L11 13l-1.7.9-2.2-4.2L4.3 12z', dot: 'M8 5.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z', slash: 'M3 13L13 3', oval: 'M8 3.5c3.3 0 6 2 6 4.5s-2.7 4.5-6 4.5S2 10.5 2 8s2.7-4.5 6-4.5z',
  arrow: 'M3 13L13 3M7.5 3H13v5.5', text: 'M3 3.5h10M8 3.5v9.5', curve: 'M2 12c2-6 4-1 6-4s3-5 6-5', measure: 'M2 8h12M2 5v6M14 5v6', upload: 'M8 11V3M5 6l3-3 3 3M3 13h10', eye: 'M1.5 8S4 3.5 8 3.5 14.5 8 14.5 8 12 12.5 8 12.5 1.5 8 1.5 8zM8 6.2a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6z',
  link: 'M6.5 9.5l3-3M7 4.5l1.3-1.3a3 3 0 0 1 4.3 4.3L11.3 9M9 11.5l-1.3 1.3a3 3 0 0 1-4.3-4.3L4.7 7', cam: 'M2 5h2.5l1-1.5h5l1 1.5H14v8H2zM8 6.5a2.3 2.3 0 1 0 0 4.6 2.3 2.3 0 0 0 0-4.6z', flag: 'M4 14V2.5h8l-2 3 2 3H4', info: 'M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zM8 7.3v3.5M8 5.2h.01', enter: 'M13 3v5H3.5M6.5 5L3.5 8l3 3', help: 'M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zM6.2 6.3a1.8 1.8 0 1 1 2.6 1.6c-.6.3-.8.7-.8 1.3M8 11.3h.01',
};
export const Icon = ({ n, s = 16, c }) => h('svg', { class: cx('ic', c), width: s, height: s, viewBox: '0 0 16 16' }, h('path', { d: P[n] || '' }));

// 範本的小圖示（和 Mac 版同一套，18×16）
const ax = 'M2.5 1.5V14H16.5', poly = (cxx, cy, r, f) => 'M' + f.map((k, i) => {
  const a = -Math.PI / 2 + i * 2 * Math.PI / f.length;
  return (cxx + Math.cos(a) * r * k).toFixed(2) + ' ' + (cy + Math.sin(a) * r * k).toFixed(2);
}).join('L') + 'z';
const bar = (x, t) => `M${x + .6} ${t}h1.4a.6.6 0 0 1 .6.6V14h-2.6V${t + .6}a.6.6 0 0 1 .6-.6z`;
const dot = (x, y, r = 1.35) => `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0z`;
const spec = (b, ps) => `M4.5 ${b}` + ps.map(([x, k]) => `L${x - .9} ${b}L${x} ${b - k}L${x + .9} ${b}`).join('') + `L16.5 ${b}`;
const gau = (x, c, w, k) => k * Math.exp(-(((x - c) / w) ** 2) / 2);
const xs = Array.from({ length: 62 }, (_, i) => 4.2 + i * .2);
const dta = b => `M4.5 ${b}H8C8.8 ${b} 8.9 ${b + .9} 9.6 ${b + .9}C10.8 ${b + .9} 11.5 ${b - 3.2} 12.2 ${b - 3.2}C12.9 ${b - 3.2} 13.4 ${b + .7} 14.4 ${b + .7}L16.5 ${b + .8}`;
const star = 'M' + Array.from({ length: 10 }, (_, i) => { const a = -Math.PI / 2 + i * Math.PI / 5, r = i % 2 ? 1.26 : 2.8; return (13.6 + Math.cos(a) * r).toFixed(2) + ' ' + (4.8 + Math.sin(a) * r).toFixed(2); }).join('L') + 'z';
const rr = (x, y, w, k) => `M${x} ${y}h${w}v${k}h${-w}z`;
// [線條, 細線條, 填滿, 淡色填滿]
const TI = {
  line: [ax + 'M5 11L8 7.5L11.5 9L15.5 3.5'], scatter: [ax, '', [[5.5, 10.5], [7.5, 7.5], [10, 9.5], [12, 5.5], [15, 4]].map(p => dot(...p)).join('')],
  bar: [ax + bar(4.5, 9) + bar(8.4, 4) + bar(12.3, 6.5)], combo: ['M2.5 1.5V14H15.5V1.5' + bar(4.8, 9.5) + bar(9.2, 8) + 'M5 5.5L9.5 3.5L13 4.8'],
  radar: [poly(9, 8, 6.6, [1, 1, 1, 1, 1, 1]), '', '', poly(9, 8, 6.6, [.75, .5, .7, .4, .62, .45])],
  compare: [ax, dot(5.5, 11, 1.2) + dot(8.5, 8, 1.2) + dot(11.5, 10.5, 1.2), star],
  series: [ax, [0, 2.7, 5.4].map(d => `M${4.8 + d} 3.5C${8.2 + d} 3.5 ${7 + d} 11.8 ${10.4 + d} 11.8`).join('')],
  xrd: [ax, spec(12, [[7, 3.2], [11.5, 4.2]]) + spec(6.8, [[7, 3], [11.5, 4.3]])],
  xps: [ax + 'M' + xs.map(x => x.toFixed(1) + ' ' + (12.8 - gau(x, 8, 1.5, 5) - gau(x, 12, 1.7, 8.5)).toFixed(2)).join('L'), '', '',
    `M4.2 12.8L` + xs.map(x => x.toFixed(1) + ' ' + (12.8 - gau(x, 8, 1.5, 5)).toFixed(2)).join('L') + 'L16.4 12.8z'],
  dta: [ax, dta(12.2) + dta(7.4) + 'M12.2 .8V3', 'M10.9 2.3H13.5L12.2 3.9z'],
  surface: ['', 'M2.5 2V11.2L8.6 14.6L16.2 11.2M5.4 6.6Q10.4 -2.4 16 5.6M3.4 10Q8.2 1.9 13.4 9.4M4.4 8.3Q9.3 -.2 14.7 7.5M5.4 6.6L3.4 10M10.6 3.8L8.4 7.2M16 5.6L13.4 9.4'],
  linescan: ['', rr(2.5, 1.2, 14, 3.4) + 'M4 2.9H15M2.5 6.2V14.5H16.5M4.5 7.6H8L11 13H16M4.5 13H8L11 7.6H16'],
  photo: [rr(2.5, 2.5, 14, 13), dot(11.2, 8.2, 1.6) + 'M9.5 13H14.5', dot(7.1, 7.1, 2.1)],
  multi: [[[2.5, 2], [10, 2], [2.5, 8.8], [10, 8.8]].map(([x, y]) => rr(x, y, 6, 5.4)).join('')],
};
export function TIcon({ t, c, dim }) {
  const [a, b, f, s] = TI[t === 'grouped' ? 'bar' : t] || [ax];
  return h('svg', { class: cx('tic', c), width: 18, height: 16, viewBox: '0 0 18 16', style: dim ? { opacity: .45 } : undefined },
    a && h('path', { d: a, 'stroke-width': 1.35 }), b && h('path', { d: b, 'stroke-width': 1.05 }), f && h('path', { d: f, class: 'fill' }), s && h('path', { d: s, class: 'soft' }));
}

// ── 共用小元件 ────────────────────────────────────────────────────────
export const Btn = ({ on, icon, main, danger, plain, link, small, disabled, tip, c, children, ...rest }) =>
  h('button', { type: 'button', class: cx('btn', main && 'main', danger && 'danger', plain && 'plain', link && 'link', small && 'small', c), onclick: on, disabled, title: tip, ...rest },
    icon && h(Icon, { n: icon, s: small ? 13 : 15 }), children);
export const IBtn = ({ icon, on, tip, c, s = 15, disabled, ...rest }) =>
  h('button', { type: 'button', class: cx('ibtn', c), onclick: on, title: tip, 'aria-label': tip, disabled, ...rest }, h(Icon, { n: icon, s }));
/** 分段切換：items＝[[值, 文字或圖示, 說明]] */
export const Seg = ({ v, items, on, tip, c, full }) => h('div', { class: cx('seg', full && 'full', c), title: tip, role: 'radiogroup' }, items.map(([id, t, help]) =>
  h('button', { type: 'button', key: id, class: id === v ? 'on' : '', role: 'radio', 'aria-checked': String(id === v), title: help, onclick: () => id !== v && on(id) }, t)));
/** 下拉選單：items＝[[值, 文字]]；null＝分隔線 */
export const Sel = ({ v, items, on, tip, disabled, style, c }) => h('select', { class: cx('sel', c), value: v, title: tip, disabled, style, onchange: e => on(e.target.value) },
  items.map((it, i) => it ? h('option', { key: it[0], value: it[0] }, it[1]) : h('hr', { key: 'hr' + i })));
export const Switch = ({ v, on, disabled }) => h('button', { type: 'button', class: cx('switch', v && 'on'), role: 'switch', 'aria-checked': String(!!v), disabled, onclick: () => on(!v) }, h('i'));
export const Check = ({ v, on, children, tip }) => h('label', { class: 'check', title: tip }, h('input', { type: 'checkbox', checked: v, onchange: e => on(e.target.checked) }), h('span', null, children));
export const Spin = ({ s = 16 }) => h('span', { class: 'spin', style: { width: s + 'px', height: s + 'px' } });

/** 輸入框：打字時先留在框裡，Esc 改回原本的內容、Enter 完成；number＝靠右、只在讀得出數字時才寫回 */
export function Field({ v, on, prompt, w, number, right, c, tip, onEnter, autofocus, live = true, onblur }) {
  const shown = v == null ? '' : String(v);
  const [d, setD] = useState(null), start = useRef('');
  const put = s => { setD(s); if (live) on(s); };
  return h('input', {
    class: cx('field', (number || right) && 'num', c), style: w ? { width: w + 'px' } : undefined, value: d ?? shown, placeholder: prompt, title: tip, spellcheck: 'false', autofocus,
    onfocus: () => { start.current = shown; setD(shown); },
    oninput: e => put(e.target.value),
    onblur: () => { if (!live && d != null && d !== shown) on(d); setD(null); onblur && onblur(); },
    onkeydown: e => {
      if (e.isComposing) return;
      if (e.key === 'Escape') { e.stopPropagation(); if (live) on(start.current); setD(start.current); const t = e.target; queueMicrotask(() => t.blur()); }
      if (e.key === 'Enter') { e.preventDefault(); if (onEnter) { if (!live) on(d ?? shown); onEnter(); } else e.target.blur(); }
    },
  });
}
/** 數字：空白＝沒有值（自動） */
export const NumField = ({ v, on, prompt, w = 72, tip }) => h(Field, {
  v: v == null ? '' : typeof v === 'number' ? g(v) : v, prompt, w, tip, number: true,
  on: s => { const t = s.trim(); if (t === '') on(null); else if (num(t) !== null) on(num(t)); },
});
/** 範圍：兩格都空白＝自動；兩格都是數字才寫回 */
export function RangeFields({ v, on }) {
  const [d, setD] = useState(null);
  const now = d || (v ? [g(v[0]), g(v[1])] : ['', '']);
  useEffect(() => { const p = d && d.map(num); if (d && !(v ? p[0] === v[0] && p[1] === v[1] : p.some(x => x === null))) setD(null); }, [v ? v.join('|') : '']);
  const put = (i, s) => {
    const n = [...now]; n[i] = s; setD(n);
    const p = n.map(num);
    if (n.every(x => x.trim() === '')) { if (v) on(null); } else if (p.every(x => x !== null) && !(v && p[0] === v[0] && p[1] === v[1])) on(p);
  };
  return h('span', { class: 'range', title: T('空白時自動') }, h(Field, { v: now[0], on: s => put(0, s), prompt: T('自動'), w: 64, number: true }), h('i', null, '–'),
    h(Field, { v: now[1], on: s => put(1, s), prompt: T('自動'), w: 64, number: true }));
}

// ── 彈出選單（右鍵、按鈕的下拉）：項目＝{t 文字, on, check, off, danger, sub, head} 或 null（分隔線）──────
let menu = null;
export function openMenu(x, y, items, align) { menu = { x, y, items: items.filter(i => i !== undefined && i !== false), align, id: Date.now() }; emit(); }
export function closeMenu() { if (menu) { menu = null; emit(); } }
export const menuAt = (e, items, align) => { e.preventDefault(); e.stopPropagation(); const r = e.currentTarget.getBoundingClientRect(); openMenu(align === 'right' ? r.right : r.left, r.bottom + 4, items, align); };
export const context = (e, items) => { e.preventDefault(); e.stopPropagation(); openMenu(e.clientX, e.clientY, items); };
function MenuList({ items, x, y, align, sub }) {
  const ref = useRef(null), [pos, setPos] = useState(null), [open, setOpen] = useState(-1);
  useEffect(() => {
    const r = ref.current.getBoundingClientRect(), W = innerWidth, H = innerHeight;
    let l = align === 'right' ? x - r.width : x;
    if (l + r.width > W - 6) l = sub ? Math.max(6, sub.left - r.width + 4) : W - 6 - r.width;
    setPos([Math.max(6, l), Math.max(6, Math.min(y, H - 6 - r.height))]);
  }, [x, y]);
  return h('div', { ref, class: 'menu', style: { left: (pos ? pos[0] : x) + 'px', top: (pos ? pos[1] : y) + 'px', visibility: pos ? 'visible' : 'hidden' }, onpointerdown: e => e.stopPropagation(), oncontextmenu: e => e.preventDefault() },
    items.map((it, i) => !it ? h('hr', { key: i }) : it.head ? h('div', { key: i, class: 'mhead' }, it.head) : it.grid ? h('div', { key: i, class: 'mgrid' }, it.grid.map(x => h('button', { key: x.t, onclick: () => { closeMenu(); x.on(); } }, x.t))) : h('div', {
      key: i, class: cx('mi', it.off && 'off', it.danger && 'danger', open === i && 'open'), title: it.tip,
      onpointerenter: e => { setOpen(it.sub ? i : -1); it.r = e.currentTarget.getBoundingClientRect(); },
      onclick: e => { if (it.off) return; if (it.sub) { it.r = e.currentTarget.getBoundingClientRect(); setOpen(i); return; } if (!it.keep) closeMenu(); it.on(); },
    }, h('span', { class: 'mk' }, it.check && h(Icon, { n: 'check', s: 12 })), h('span', { class: 'mt' }, it.t), it.key && h('kbd', null, it.key), it.sub && h(Icon, { n: 'right', s: 11 }),
      open === i && it.sub && it.r && h(MenuList, { items: it.sub, x: it.r.right - 4, y: it.r.top - 5, sub: it.r }))));
}
export function MenuHost() {
  useEffect(() => {
    const off = () => closeMenu(), key = e => e.key === 'Escape' && menu && (e.stopPropagation(), closeMenu());
    window.addEventListener('pointerdown', off); window.addEventListener('blur', off); window.addEventListener('keydown', key, true);
    return () => { window.removeEventListener('pointerdown', off); window.removeEventListener('blur', off); window.removeEventListener('keydown', key, true); };
  }, []);
  return menu ? h('div', { key: menu.id }, h(MenuList, menu)) : h('div');
}
/** 元素目前的大小（跟著視窗、面板變） */
export function useSize(ref) {
  const [s, set] = useState([0, 0]);
  const at = useRef({});
  useEffect(() => {                                       // 元素換掉了（切換畫面）就改看新的那個
    const el = ref.current, w = at.current;
    if (el === w.el) return;
    if (w.o) w.o.disconnect();
    w.el = el; w.o = null;
    if (!el) return;
    w.o = new ResizeObserver(() => set(p => (p[0] === el.clientWidth && p[1] === el.clientHeight ? p : [el.clientWidth, el.clientHeight])));
    w.o.observe(el);
  });
  useEffect(() => () => at.current.o && at.current.o.disconnect(), []);
  return s;
}
