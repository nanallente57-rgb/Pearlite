// 照片＋掃描線：線掃的照片條、疊在照片上（對照 Mac 版的 PhotoScan.swift）
// 掃描線＝照片上的兩個點：起點＝線掃的第一個距離、終點＝最後一個；在畫布上直接拖兩端
import { api, Btn, clamp, cx, drag, emit, h, IBtn, Icon, imgURL, Seg, T, useEffect, useRef, useState } from './lib.js';
import { choice, importPhoto, moveBoundary, opt, photoPath, roundForAxis, S, say, setOption, setOptions, setOptionsLive, setTable, spec, table } from './core.js';
import { CardHead, photo, PhotoHead, PhotoStage, Pill, segDist } from './photo.js';

export const isStack = () => choice('layout') === 'stack';
const color = () => (choice('scan_color') === 'white' ? '#fff' : '#FFD400');
const add = (p, v, k = 1) => ({ x: p.x + v.x * k, y: p.y + v.y * k });

// ── 掃描線（照片像素；strip 照片條的高、curve 曲線區的高：照片高的比例，正＝掃描方向的左手邊）──
const len = q => Math.hypot(q.p1.x - q.p0.x, q.p1.y - q.p0.y);
const uv = q => { const l = Math.max(len(q), 1e-6); return { x: (q.p1.x - q.p0.x) / l, y: (q.p1.y - q.p0.y) / l }; };
const nv = q => { const u = uv(q); return { x: u.y, y: -u.x }; };
const mid = q => ({ x: (q.p0.x + q.p1.x) / 2, y: (q.p0.y + q.p1.y) / 2 });
function room(p, d, s) {
  const t = [];
  if (d.x > 1e-9) t.push((s.w - p.x) / d.x); else if (d.x < -1e-9) t.push(-p.x / d.x);
  if (d.y > 1e-9) t.push((s.h - p.y) / d.y); else if (d.y < -1e-9) t.push(-p.y / d.y);
  return Math.max(0, t.length ? Math.min(...t) : 0);
}
/** 疊加時曲線畫在哪邊、多高（和引擎的 auto_curve_h 一樣：哪邊空間大就畫哪邊） */
function curveH(q, s) {
  if (q.curve != null) return q.curve;
  const n = nv(q), up = room(mid(q), n, s), dn = room(mid(q), { x: -n.x, y: -n.y }, s), k = Math.min(0.45 * s.h, 0.7 * Math.max(up, dn)) / s.h;
  return up >= dn ? k : -k;
}
function band(q, stack, s) { const n = nv(q), k = stack ? q.strip * s.h / 2 : curveH(q, s) * s.h, a = stack ? -k : 0; return [add(q.p0, n, a), add(q.p1, n, a), add(q.p1, n, k), add(q.p0, n, k)]; }
function grips(q, stack, s) { const n = nv(q), m = mid(q); if (stack) { const k = q.strip * s.h / 2; return [add(m, n, k), add(m, n, -k)]; } return [add(m, n, curveH(q, s) * s.h)]; }
const moved = (q, d) => ({ ...q, p0: add(q.p0, d), p1: add(q.p1, d) });
const near = (a, b, tol = 0.5) => !!a && !!b && Math.hypot(a.p0.x - b.p0.x, a.p0.y - b.p0.y) < tol && Math.hypot(a.p1.x - b.p1.x, a.p1.y - b.p1.y) < tol;

const size = () => { const p = photo(); return p && p.w ? p : null; };
export function geom() {
  const s = size();
  if (!s) return null;
  const v = Array.isArray(opt('scan')) && opt('scan').length >= 4 ? opt('scan') : [0.1, 0.5, 0.9, 0.5], n = k => (typeof opt(k) === 'number' ? opt(k) : null);
  return { p0: { x: v[0] * s.w, y: v[1] * s.h }, p1: { x: v[2] * s.w, y: v[3] * s.h }, strip: n('strip_h') ?? 0.12, curve: n('curve_h') };
}
function setScan(q, live, exact) {
  const s = size(), r = v => Math.round(v * 1e5) / 1e5, f = v => Math.round(v * 1e4) / 1e4;
  if (!s) return;
  const kv = { scan: [r(q.p0.x / s.w), r(q.p0.y / s.h), r(q.p1.x / s.w), r(q.p1.y / s.h)], strip_h: f(q.strip), curve_h: q.curve == null ? null : f(q.curve) };
  if (exact === false && opt('scan_exact') !== undefined) kv.scan_exact = null;
  live ? setOptionsLive(kv) : setOptions(kv);
}
const ratioOf = () => spec() && spec().photo && spec().photo.stripRatio;
/** 照片條鎖定比例：框的高÷長＝照片條在圖上的高÷寬（不會被壓扁） */
const isLocked = () => opt('strip_lock') !== false && !!ratioOf();
function lock(q, byHeight) {
  const s = size(), r = ratioOf();
  if (!s || !r) return q;
  if (!byHeight) return { ...q, strip: r * len(q) / s.h };
  const l = q.strip * s.h / r, m = mid(q), u = uv(q);
  return { ...q, p0: add(m, u, -l / 2), p1: add(m, u, l / 2) };
}
/** 方向鍵微調。照片條：移的是照片（X 軸不動，掃描線往反方向走）；疊在照片上：移的是線掃 */
export function nudge(dx, dy, big) {
  const s = size();
  let q = geom();
  if (!q) return;
  if (q.curve == null) q.curve = curveH(q, s);
  const k = Math.max(1, s.w / 800) * (big ? 10 : 1), u = uv(q), n = nv(q);
  q = moved(q, isStack() ? { x: (-dx * u.x + dy * n.x) * k, y: (-dx * u.y + dy * n.y) * k } : { x: dx * k, y: dy * k });
  if (isStack()) S.liveStrip = true;             // 照片條：畫布先自己畫，不等新圖
  setScan(q, true);
}
/** 等照片讀好（知道像素大小） */
const ready = rel => new Promise(ok => { const p = photo(rel); if (!p || p.w || p.bad) return ok(); p.img.addEventListener('load', () => ok()); p.img.addEventListener('error', () => ok()); });
export async function addPhoto(path) {
  const serial = S.serial, key = spec().photo.key, rel = await importPhoto(path);
  if (!rel || serial !== S.serial) return;
  setOptions({ [key]: rel, scan: null, curve_h: null });
  await ready(rel);
  if (serial !== S.serial) return;
  if (isLocked()) setScan(lock(geom()));
  S.photoEditing = true; emit();
  guess(false);
}
/** 照片上已經畫了彩色掃描線（EDS 軟體匯出的照片常有）就直接用它 */
async function guess(announce) {
  const serial = S.serial, r = await api('scan_guess', { path: photoPath(), doc: S.doc }).catch(() => ({}));
  if (serial !== S.serial) return;
  const use = (a, t, exact) => { setOptions({ scan: a, curve_h: null, ...(exact && { scan_exact: true }) }); if (isLocked()) setScan(lock(geom())); say(t); };
  if (r.scan && r.scan.length === 4) use(r.scan, T('找到照片上畫好的掃描線'), true);
  else if (!announce && r.fit && r.fit.length === 4) use(r.fit, T('掃描線長度已照照片的比例設好，拖到掃描的位置'));
  else if (announce) say(T('照片上沒有找到畫好的彩色掃描線，直接拖兩端來調整'));
}

// ── 畫掃描線、範圍框（設定面板的縮圖、畫布上的調整共用）──
export function ScanLayer({ q, s, k, stack, full, ticks = [], aligned, tick, label }) {
  const P = p => `${(p.x * k).toFixed(1)} ${(p.y * k).toFixed(1)}`, W = s.w * k, H = s.h * k, b = 'M' + band(q, stack, s).map(P).join('L') + 'z', line = `M${P(q.p0)}L${P(q.p1)}`, u = uv(q), n = nv(q), half = stack ? q.strip * s.h / 2 : 0.05 * s.h, ang = Math.atan2(u.y, u.x) * 180 / Math.PI;
  return h('svg', { class: 'layer', width: W, height: H },
    stack ? [h('path', { d: `M0 0H${W}V${H}H0z${b}`, fill: 'rgba(0,0,0,.42)', 'fill-rule': 'evenodd' }), h('path', { d: b, fill: 'none', stroke: 'rgba(255,255,255,.85)' })] : h('path', { d: b, fill: 'rgba(255,255,255,.1)', stroke: 'rgba(255,255,255,.8)', 'stroke-dasharray': '4 3' }),
    h('path', { d: line, stroke: 'rgba(0,0,0,.35)', 'stroke-width': full ? 4 : 3 }), h('path', { d: line, stroke: color(), 'stroke-width': full ? 2 : 1.5 }),
    ticks.map((f, i) => {
      if (f <= 0 || f >= 1) return null;
      const c = add(q.p0, u, len(q) * f), a = add(c, n, half), d = `M${P(a)}L${P(add(c, n, -half))}`, on = i === tick;
      return h('g', { key: i }, h('path', { d, stroke: 'rgba(0,0,0,.35)', 'stroke-width': on ? 4.5 : 3 }), h('path', { d, stroke: aligned || on ? 'var(--accent)' : '#fff', 'stroke-width': on ? 2.5 : aligned ? 2 : 1.2, 'stroke-dasharray': aligned || on ? undefined : '3 2' }), on && label && h(Pill, { x: a.x * k, y: a.y * k - 16, t: label }));
    }),
    full && [[q.p0, T('起'), -1], [q.p1, T('訖'), 1]].map(([p, t, o]) => { const d = 12 + (Math.abs(u.x) * t.length * 7 + Math.abs(u.y) * 14) / 2; return h('g', { key: o }, h('circle', { cx: p.x * k, cy: p.y * k, r: 7, class: 'grip' }), h('text', { x: p.x * k + u.x * d * o, y: p.y * k + u.y * d * o + 4, 'text-anchor': 'middle', class: 'pilltext shade' }, t)); }),
    full && grips(q, stack, s).map((p, i) => h('rect', { key: 'g' + i, x: -12, y: -4, width: 24, height: 8, rx: 4, class: 'grip', transform: `translate(${P(p)}) rotate(${ang})` })));
}
export function ScanBlock() {
  const p = photo(), s = size(), q = geom(), stack = isStack();
  if (!p) return null;
  if (!s) return h('div', { class: 'block' }, h(PhotoHead, { add: addPhoto }), p.bad && h('small', null, T('找不到這張照片的檔案')));
  const k = Math.min(140, 290 * s.h / s.w) / s.h;
  return h('div', { class: 'block' }, h(PhotoHead, { add: addPhoto }),
    h('button', { class: 'pthumb', style: { width: s.w * k + 'px', height: s.h * k + 'px' }, onclick: () => { S.photoEditing = true; emit(); }, title: stack ? T('在畫布上調整照片條的範圍') : T('在畫布上調整掃描線') }, h('img', { src: imgURL(photoPath(), 600), draggable: 'false' }), h(ScanLayer, { q, s, k, stack })),
    h('small', null, stack ? T('點照片調整照片條截哪一段；在圖上點照片條可以用方向鍵微調。') : T('點照片調整掃描線；曲線沿著掃描線畫，比例尺照掃描線的長度算。')));
}

// ── 找照片上的分層邊緣（吸附用）：亮暗＋粗糙度（反應層粗、基材平滑，亮暗不一定不同）──
const grays = new Map();
function gray(p) {
  if (grays.has(p.url)) return grays.get(p.url);
  const f = Math.min(1, 1600 / p.w), w = Math.round(p.w * f), H = Math.round(p.h * f), c = document.createElement('canvas');
  c.width = w; c.height = H;
  const x = c.getContext('2d', { willReadFrequently: true });
  x.drawImage(p.img, 0, 0, w, H);
  const d = x.getImageData(0, 0, w, H).data, g = new Float32Array(w * H);
  for (let i = 0; i < g.length; i++) g[i] = d[i * 4] * 0.299 + d[i * 4 + 1] * 0.587 + d[i * 4 + 2] * 0.114;
  const b = blur(g, w, H, 2), e = g.map((v, i) => Math.abs(v - b[i])), o = { w, h: H, g, rough: blur(e, w, H, 4) };
  grays.clear(); grays.set(p.url, o);
  return o;
}
function blur(a, w, H, r) {                      // 方框模糊（積分圖）
  const W = w + 1, I = new Float64Array(W * (H + 1)), o = new Float32Array(w * H);
  for (let y = 0; y < H; y++) for (let x = 0, row = 0; x < w; x++) { row += a[y * w + x]; I[(y + 1) * W + x + 1] = I[y * W + x + 1] + row; }
  for (let y = 0; y < H; y++) for (let x = 0; x < w; x++) {
    const x0 = Math.max(0, x - r), x1 = Math.min(w, x + r + 1), y0 = Math.max(0, y - r), y1 = Math.min(H, y + r + 1);
    o[y * w + x] = (I[y1 * W + x1] - I[y0 * W + x1] - I[y1 * W + x0] + I[y0 * W + x0]) / ((y1 - y0) * (x1 - x0));
  }
  return o;
}
/** 沿著掃描線（t＝離起點幾個像素）的邊緣強度：橫跨線的方向取平均、平滑後取變化量，最強的幾處≈1 */
function edges(G, q, s, t0, n, hw) {
  const u = uv(q), v = nv(q), st = Math.max(1, hw / 4), fx = G.w / s.w, fy = G.h / s.h, A = new Float64Array(n).fill(NaN), R = new Float64Array(n).fill(NaN);
  for (let i = 0; i < n; i++) {
    let a = 0, r = 0, c = 0;
    for (let k = -hw; k <= hw; k += st) {
      const x = Math.round((q.p0.x + u.x * (t0 + i) + v.x * k) * fx), y = Math.round((q.p0.y + u.y * (t0 + i) + v.y * k) * fy);
      if (x >= 0 && y >= 0 && x < G.w && y < G.h) { a += G.g[y * G.w + x]; r += G.rough[y * G.w + x]; c++; }
    }
    if (c) { A[i] = a / c; R[i] = r / c; }
  }
  const grad = (P, d) => {
    const m = P.map((_, i) => { let a = 0, c = 0; for (let j = Math.max(0, i - 2); j <= Math.min(n - 1, i + 2); j++) if (!isNaN(P[j])) { a += P[j]; c++; } return c ? a / c : NaN; });
    const o = new Float64Array(n);
    for (let i = d; i < n - d; i++) if (!isNaN(m[i - d]) && !isNaN(m[i + d])) o[i] = Math.abs(m[i + d] - m[i - d]);
    const top = [...o].sort((a, b) => a - b)[Math.floor((n - 1) * 0.98)];
    return top > 0 ? o.map(x => Math.min(1, x / top)) : o;
  };
  const a = grad(A, 2), b = grad(R, 4);
  return a.map((x, i) => Math.max(x, b[i]));
}
/** 在拖到的位置附近找一個讓「數據的分區交界」正好落在照片分層邊緣上的位置；對得夠好才回傳 */
function align(q, grab, R, p, stack, ticks) {
  const fr = ticks.filter(f => f > 0.01 && f < 0.99), l = len(q);
  if (grab === 'band' || opt('scan_exact') === true || !fr.length || l <= 20) return null;
  const tol = Math.max(2, Math.floor(p.w / 320)), hw = stack ? clamp(q.strip * p.h / 2, 4, 25) : 10, Rg = Math.max(R, 0.25 * l), t0 = -Rg - tol - 4, n = Math.floor(l + 2 * Rg + 2 * tol + 8);
  const E = edges(gray(p), q, p, t0, n, hw), D = E.map((_, i) => { let m = 0; for (let j = Math.max(0, i - tol); j <= Math.min(n - 1, i + tol); j++) if (E[j] > m) m = E[j]; return m; }), mean = D.reduce((a, b) => a + b, 0) / n;
  const score = (A, d, all) => {
    const v = fr.map(f => (!all && grab === 'p0' ? d + f * (l - d) : !all && (grab === 'p1' || grab === 'draw') ? f * (l + d) : f * l + d)).map(t => A[Math.round(t - t0)] || 0).sort((a, b) => b - a);
    const keep = v.slice(0, Math.max(1, v.length - Math.floor(v.length / 3)));       // 最對不上的三分之一不算（有的交界在照片上看不出邊緣）
    return keep[keep.length - 1] < 0.35 ? 0 : keep.reduce((a, b) => a + b, 0) / keep.length;
  };
  let best = 0, bs = score(D, 0), top = 0;
  for (let i = 1; i <= R; i++) for (const d of [i, -i]) { const x = score(D, d); if (x > bs + 1e-9) { bs = x; best = d; } }
  for (let d = -Rg; d <= Rg; d++) top = Math.max(top, score(D, d, true));
  if (bs < Math.max(0.6, 2 * mean) || bs < 0.85 * top) return null;                    // 對得不夠好、照片到處都是邊緣、或只是巧合就不吸
  let fs = score(E, best);
  for (let c = best, d = c - tol; d <= c + tol; d++) { const x = score(E, d); if (x > fs + 1e-9) { fs = x; best = d; } }
  const u = uv(q), d = { x: u.x * best, y: u.y * best };
  return grab === 'p0' ? { ...q, p0: add(q.p0, d) } : grab === 'p1' || grab === 'draw' ? { ...q, p1: add(q.p1, d) } : moved(q, d);
}
const inside = (p, a) => { let s = 0; for (let i = 0; i < a.length; i++) { const b = a[i], c = a[(i + 1) % a.length], k = (c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x); if (k) { if (!s) s = k; else if (k > 0 !== s > 0) return false; } } return true; };
/** 接近水平、垂直時自動對齊（2° 以內）；按住 Shift 每 15° 一格 */
function angle(p, a, shift) {
  const dx = p.x - a.x, dy = p.y - a.y, l = Math.hypot(dx, dy), st = shift ? Math.PI / 12 : Math.PI / 2;
  let t = Math.atan2(dy, dx);
  const r = Math.round(t / st) * st;
  if (shift || Math.abs(t - r) < Math.PI / 90) t = r;
  return l ? { x: a.x + l * Math.cos(t), y: a.y + l * Math.sin(t) } : p;
}

// ── 畫布上的調整：照片放大，直接拖掃描線 ──
export function ScanEditor() {
  const p = photo(), s = size(), stack = isStack(), box = useRef(null), [now, setNow] = useState(null), [tick, setTick] = useState(null), [snap, setSnap] = useState(false), [b, setB] = useState(null), last = useRef(null), [cursor, setCursor] = useState('');
  useEffect(() => { box.current.focus(); }, []);
  useEffect(() => { let on = true; api('scan_bounds', { doc: S.doc }).then(r => on && r.range && setB({ bounds: r.bounds || [], range: r.range, rows: r.rows }), () => {}); return () => { on = false; }; }, [S.doc.tables]);
  if (!p || !s) return h('div', { class: 'editor', ref: box, tabindex: 0 }, h('div', { class: 'stage center' }, p && p.bad ? T('找不到照片') : ''));
  const q = now || geom(), span = b ? b.range[1] - b.range[0] : 0, base = span > 0 ? b.bounds.map(v => (v - b.range[0]) / span) : [], ticks = base.map((f, i) => (tick && tick.i === i ? tick.f : f)), aligned = snap || near(q, last.current);
  const pick = (c, tol) => {
    const d = a => Math.hypot(a.x - c.x, a.y - c.y), u = uv(q), n = nv(q), half = stack ? q.strip * s.h / 2 : 0.05 * s.h;
    if (d(q.p0) < tol) return 'p0';
    if (d(q.p1) < tol) return 'p1';
    if (grips(q, stack, s).some(a => d(a) < tol)) return 'band';
    const i = base.findIndex(f => { const m = add(q.p0, u, len(q) * f); return f > 0 && f < 1 && segDist(c, add(m, n, half), add(m, n, -half)) < tol * 0.4; });
    if (i >= 0) return i;
    return inside(c, band(q, stack, s)) || segDist(c, q.p0, q.p1) < tol ? 'move' : 'draw';
  };
  const down = (e, at, k) => {
    e.preventDefault(); box.current.focus();
    const c = at(e), grab = pick(c, 12 / k), o = !stack && q.curve == null ? { ...q, curve: curveH(q, s) } : q, rIn = 12 / k, rOut = 22 / k;
    let n = o, on = false, quiet = 0, hold = near(q, last.current) ? q : null, f = null;       // 剛吸好又來拖＝要微調：離開附近之前不吸
    const pos = v => { const r = v.currentTarget.getBoundingClientRect(); return { x: (v.clientX - r.left) / k, y: (v.clientY - r.top) / k }; };
    drag(e, { min: grab === 'draw' ? 8 : 1, move: v => {
      const a = pos(v), u = uv(o), nn = nv(o);
      if (typeof grab === 'number') {                // 拖區域交界：沿掃描線，不能越過隔壁的交界
        f = clamp(((a.x - o.p0.x) * u.x + (a.y - o.p0.y) * u.y) / len(o), (grab ? base[grab - 1] : 0) + 0.004, (grab < base.length - 1 ? base[grab + 1] : 1) - 0.004);
        return setTick({ i: grab, f });
      }
      n = { ...o };
      if (grab === 'p0') n.p0 = angle(a, o.p1, v.shiftKey); else if (grab === 'p1') n.p1 = angle(a, o.p0, v.shiftKey); else if (grab === 'move') n = moved(o, { x: a.x - c.x, y: a.y - c.y }); else if (grab === 'draw') { n.p0 = c; n.p1 = angle(a, c, v.shiftKey); } else {
        const d = ((a.x - mid(o).x) * nn.x + (a.y - mid(o).y) * nn.y) / s.h;
        if (stack) n.strip = clamp(2 * Math.abs(d), 0.02, 1); else n.curve = Math.abs(d) < 0.03 ? (d < 0 ? -0.03 : 0.03) : clamp(d, -1, 1);
      }
      const lk = stack && isLocked();
      if (lk) n = lock(n, grab === 'band');
      if (hold && !near(n, hold, rOut)) hold = null;
      const g = !v.ctrlKey && Date.now() >= quiet && !hold && align(n, grab, on ? rOut : rIn, p, stack, base);      // 吸附：靠近就吸、拉開多一點才放；按住 Ctrl 不吸
      if (g) { on = true; n = lk ? lock(g) : g; } else if (on) { on = false; quiet = Date.now() + 600; }
      setSnap(on); setNow(n);
    }, end: (_, did) => {
      if (typeof grab === 'number') {
        if (f != null) {
          const old = b.bounds[grab], to = b.range[0] + f * span;
          setB({ ...b, bounds: b.bounds.map((v, i) => (i === grab ? to : v)), rows: null });
          const key = 'regions';
          if (b.rows && !table(key).rows.some(r => r.some(x => x))) setTable(key, { columns: ['x0', 'x1', 'label'], rows: b.rows });
          moveBoundary(old, to, span);
        }
        return setTick(null);
      }
      if (grab !== 'band') last.current = on ? n : null;
      if (did && n !== o) setScan(n, false, grab === 'band' ? undefined : false);       // 自己移過＝不再是儀器給的位置
      setNow(null); setSnap(false);
    } });
  };
  const key = e => {
    const done = e.key === 'Enter' || e.key === 'Escape', d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
    if (e.target !== e.currentTarget && e.key === 'Enter') return;
    if (done) { e.stopPropagation(); S.photoEditing = false; return emit(); }
    if (!d) return;
    e.preventDefault();
    let c = geom();
    if (!stack && c.curve == null) c.curve = curveH(c, s);
    if (e.altKey) {
      if (d[1]) return;
      const m = mid(c), a = d[0] * 0.5 * Math.PI / 180, r = z => ({ x: m.x + (z.x - m.x) * Math.cos(a) - (z.y - m.y) * Math.sin(a), y: m.y + (z.x - m.x) * Math.sin(a) + (z.y - m.y) * Math.cos(a) });
      c = { ...c, p0: r(c.p0), p1: r(c.p1) };
    } else { const st = Math.max(1, s.w / 800) * (e.shiftKey ? 10 : 1); c = moved(c, { x: d[0] * st, y: d[1] * st }); }
    setScan(c);
  };
  return h('div', { class: 'editor', ref: box, tabindex: 0, onkeydown: key },
    h(PhotoStage, { p, w: s.w, h: s.h, down, cursor, onmove: (a, k) => { if (!now && !tick) { const g = pick(a, 12 / k); setCursor(typeof g === 'number' ? 'col-resize' : g === 'draw' ? 'crosshair' : g === 'move' ? 'move' : 'pointer'); } } },
      k => h(ScanLayer, { q, s, k, stack, full: true, ticks, aligned, tick: tick ? tick.i : null, label: tick && roundForAxis(b.range[0] + tick.f * span, span) })),
    h('div', { class: 'tools' }, h('div', { class: 'row wrap' }, h('b', null, stack ? T('照片條範圍') : T('掃描線')), aligned && h('span', { class: 'accent row', title: T('數據的分區交界正好落在照片上的分層邊緣') }, h(Icon, { n: 'check', s: 12 }), T('已對齊分層')), h('span', { class: 'grow' }),
      stack && ratioOf() && h(Btn, { c: cx(isLocked() && 'on'), icon: 'link', tip: T('鎖定時照片條不變形'), on: () => { if (!isLocked()) setScan(lock(geom())); setOption('strip_lock', !isLocked()); } }, T('鎖定比例')),
      h(ScanColor), h(Btn, { on: () => guess(true), tip: T('照片上已經畫了彩色掃描線（EDS 軟體匯出的照片常有）就直接用它') }, T('自動找線')), h(Btn, { main: true, on: () => { S.photoEditing = false; emit(); } }, T('完成'))),
    h('small', null, T('拖動端點或中間調整掃描線，虛線刻度可以調整區域交界；方向鍵微調'))));
}
const ScanColor = () => h('span', { class: 'dots big' }, [['yellow', T('黃線'), '#FFD400'], ['white', T('白線'), '#fff']].map(([id, t, c]) => h('button', { key: id, title: t, class: (choice('scan_color') === 'white' ? 'white' : 'yellow') === id ? 'on' : '', style: { background: c }, onclick: () => setOption('scan_color', id) })));
/** 成品圖上點照片條／照片：掃描線顏色、照片條放哪、方向鍵微調 */
export function PhotoCard({ hit, done }) {
  const stack = isStack(), ref = useRef(null), dirs = { ArrowLeft: [-1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowRight: [1, 0] };
  useEffect(() => { ref.current.focus(); }, []);
  return h('div', { class: 'card', ref, tabindex: 0, onkeydown: e => { const d = dirs[e.key]; if (d) { e.preventDefault(); nudge(...d, e.shiftKey); } } }, h(CardHead, { t: hit.title, done }),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('掃描線')), h(ScanColor)), stack && h('div', { class: 'row' }, h('span', { class: 'grow' }, T('放在')), h(Seg, { v: choice('strip_pos') === 'bottom' ? 'bottom' : 'top', items: [['top', T('上面')], ['bottom', T('下面')]], on: v => setOption('strip_pos', v) })),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, stack ? T('移動照片') : T('移動線掃')), h('span', { class: 'pad' }, [['left', 0], ['down', 90], ['down', -90], ['right', 0]].map((_, i) => { const n = Object.keys(dirs)[i]; return h(IBtn, { key: n, icon: 'arrow', style: { transform: `rotate(${[-135, -45, 135, 45][i]}deg)` }, on: e => { nudge(...dirs[n], e.shiftKey); ref.current.focus(); } }); }))),
    h('small', null, T('可以用方向鍵微調')), h(Btn, { icon: 'crop', on: () => { done(); S.photoEditing = true; emit(); } }, stack ? T('重新選範圍…') : T('調整掃描線…')));
}
