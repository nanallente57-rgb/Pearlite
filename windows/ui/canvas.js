// 中間的畫布：圖上點哪裡就在原地改哪裡（對照 Mac 版的 Canvas.swift）
import { Btn, clamp, clone, copyText, cx, drag, emit, Field, h, IBtn, Icon, NumField, RangeFields, Sel, Spin, Switch, T, useEffect, useRef, useSize, useState } from './lib.js';
import { cell, choice, docOf, docFile, endRotation, hasErrorBars, isLocal, isMicrograph, moveBoundary, openFigure, open, opt, optOr, optText, peekDoc, photoPath, refTemplate, removeRow, rotatePreview, roundForAxis, S, say, setCell, setName, setOption, setAt, setTable, spec, table, visibleOptions } from './core.js';
import { figRefs, letter, locateZoom, openProject, projectName } from './project.js';
import { CardHead, MicroCard, MicroEditor, photo, ScaleBarCard, StylePicker } from './photo.js';
import { geom, isStack, PhotoCard, ScanEditor } from './scan.js';
import { FormatBar, plain, RichBox, RichField } from './rich.js';
import { CmapGrid, ColorMode, ErrorBars, MosaicPicker, PaletteGrid, Slot } from './inspector.js';

const PAD = 14;
const hitOf = id => S.hits.find(x => x.id === id);

export function Canvas() {
  const root = useRef(null), stage = useRef(null), paper = useRef(null), [W, H] = useSize(stage), [hover, setHover] = useState(null), [edit, setEdit] = useState(null), [act, setAct] = useState(null), anchor = useRef([0, 0]);
  const close = () => setEdit(null);
  useEffect(() => { close(); setHover(null); setAct(null); }, [S.serial, S.photoEditing]);
  useEffect(() => { if (act && act.done) setAct(null); }, [S.hits]);
  useEffect(() => {
    const key = e => { if (e.key === 'Escape' && !e.defaultPrevented) close(); };
    window.addEventListener('keydown', key);
    return () => window.removeEventListener('keydown', key);
  }, []);
  const editing = S.photoEditing && photoPath(), im = S.preview, k = im && W ? Math.min((W - 2 * PAD) / im.w, (H - 2 * PAD) / im.h) : 0, w = im ? im.w * k : 0, ph = im ? im.h * k : 0;
  const rect = x => (x.id === 'figure' ? [2, 2, w + 2 * PAD - 4, ph + 2 * PAD - 4] : [PAD + x.rect[0] * w, PAD + x.rect[1] * ph, (x.rect[2] - x.rect[0]) * w, (x.rect[3] - x.rect[1]) * ph]);
  const at = e => { const r = paper.current.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
  const locate = ([x, y]) => {
    const fx = (x - PAD) / w, fy = (y - PAD) / ph;
    if (fx >= 0 && fx <= 1 && fy >= 0 && fy <= 1) for (let i = S.hits.length - 1; i >= 0; i--) { const r = S.hits[i].rect; if (r && r.length === 4 && fx >= r[0] && fx <= r[2] && fy >= r[1] && fy <= r[3]) return S.hits[i]; }
    return hitOf('figure') || null;                       // 點到白邊＝整張圖
  };
  const bound = (x, hit) => {                             // 拖到的位置換成 X 值（不能越過隔壁的交界、不能出 X 軸範圍）
    const m = hit.xmap, v = m[1] + ((x - PAD) / w - m[0]) / (m[2] - m[0]) * (m[3] - m[1]), o = S.hits.filter(z => z.kind === 'boundary' && z.id !== hit.id).map(z => z.value), eps = Math.abs(m[3] - m[1]) * 0.005;
    return clamp(v, Math.max(Math.min(m[1], m[3]), ...o.filter(z => z < hit.value)) + eps, Math.min(Math.max(m[1], m[3]), ...o.filter(z => z > hit.value)) - eps);
  };
  const expire = a => { a.done = true; setAct({ ...a }); setTimeout(() => setAct(c => (c && c.done ? null : c)), 3000); };      // 新的圖畫好之前，先留在放開的位置
  const down = e => {
    if (e.button) return;
    e.preventDefault();                                   // 不要選到圖片；輸入框照樣結束輸入
    if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur();
    const p0 = at(e), hit = locate(p0), kind = !hit ? null : hit.rot && hit.rot.length === 2 ? 'rot' : hit.kind === 'boundary' ? 'bound' : hit.drag || hit.kind === 'scalebar' ? 'text' : null;
    let a = null;
    drag(e, { min: 3, move: (v, dx, dy) => {
      if (!kind) return;
      if (!a) { close(); setHover(null); }
      a = { kind, hit, dx, dy, x: p0[0] + dx };
      if (kind === 'rot') {                               // 和 matplotlib 自己的拖動一樣：往右拖方位角變小、往下拖仰角變大
        a.elev = clamp(hit.rot[0] + dy * 0.4, -10, 90);
        a.azim = ((hit.rot[1] - dx * 0.5 + 180) % 360 + 360) % 360 - 180;
        rotatePreview(a.elev, a.azim);
      }
      setAct(a);
    }, end: (v, moved) => {
      if (!moved) {
        if (!hit) return close();
        if (hit.kind === 'mark') { S.selectedMark = hit.row; S.microMode = 'marks'; S.photoEditing = true; close(); setHover(null); return emit(); }      // 照片上的標註：直接打開標註畫面、選好它
        const r = root.current.getBoundingClientRect();
        anchor.current = [v.clientX - r.left, v.clientY - r.top];
        setEdit(hit.kind === 'boundary' ? null : hit); setHover(null);
        return;
      }
      if (!a) return;
      if (a.kind === 'rot') { endRotation(a.elev, a.azim); return setAct(null); }
      if (a.kind === 'bound') { const to = bound(a.x, hit); if (Math.abs(to - hit.value) <= 1e-9) return setAct(null); expire(a); return moveBoundary(hit.value, to, Math.abs(hit.xmap[3] - hit.xmap[1])); }
      if (hit.kind === 'scalebar') {                      // 比例尺：放在哪一半就換到那個角
        const r = rect(hit), pos = ((r[1] + r[3] / 2 + a.dy - PAD) / ph > 0.5 ? 'lower' : 'upper') + ((r[0] + r[2] / 2 + a.dx - PAD) / w > 0.5 ? ' right' : ' left');
        if (pos === choice('sb_pos')) return setAct(null);
        expire(a); return setOption('sb_pos', pos);
      }
      if (!hit.base || !hit.figpt) return setAct(null);
      expire(a);
      setOption(hit.drag, [hit.base[0] + a.dx / w * hit.figpt[0], hit.base[1] - a.dy / ph * hit.figpt[1]].map(z => Math.round(z * 10) / 10));
    } });
  };
  const cursor = act && act.kind === 'bound' ? 'col-resize' : act ? 'grabbing' : !hover ? 'default' : hover.kind === 'boundary' ? 'col-resize' : hover.drag || hover.kind === 'scalebar' || hover.rot ? 'grab' : 'pointer';
  const box = (r, on) => h('div', { class: cx('hit', on && 'on'), style: { left: r[0] + 'px', top: r[1] + 'px', width: Math.max(1, r[2]) + 'px', height: Math.max(1, r[3]) + 'px' } });
  const cur = edit && (hitOf(edit.id) || edit), show = edit && (edit.id === 'figure' || hitOf(edit.id));
  return h('div', { class: cx('canvas', S.showPanel && 'with-panel'), ref: root, onpointerdown: e => { if (e.target === e.currentTarget || e.target.classList.contains('bg')) close(); } }, h(Header),
    editing ? h('div', { key: 'edit' + editing, class: 'cbody' }, isMicrograph() ? h(MicroEditor) : h(ScanEditor))
      : h('div', { key: 'fig', class: 'cbody bg' }, h('div', { class: 'stage bg', ref: stage }, !im ? h(Spin, { s: 28 }) : k > 0 && h('div', { class: cx('paper', S.renderError && 'stale'), ref: paper, style: { width: w + 2 * PAD + 'px', height: ph + 2 * PAD + 'px', cursor }, onpointerdown: down, onpointermove: e => { if (!act) { const x = locate(at(e)); if ((x && x.id) !== (hover && hover.id)) setHover(x); } }, onpointerleave: () => setHover(null) },
        h('img', { src: im.url, draggable: 'false', style: { width: w + 'px', height: ph + 'px' } }), S.liveStrip && isStack() && h(LiveStrip, { rect, w: w + 2 * PAD, h: ph + 2 * PAD }),
        show && box(rect(cur), true), act && act.kind === 'bound' && (() => { const m = act.hit.xmap, v = bound(act.x, act.hit), r = rect(act.hit), x = PAD + (m[0] + (v - m[1]) / (m[3] - m[1]) * (m[2] - m[0])) * w; return [h('i', { key: 'l', class: 'bline', style: { left: x - 1 + 'px', top: r[1] + 'px', height: r[3] + 'px' } }), h('span', { key: 't', class: 'pill mid', style: { left: x + 'px', top: Math.max(r[1] - 22, 2) + 'px' } }, roundForAxis(v, Math.abs(m[3] - m[1])))]; })(),
        act && act.kind === 'text' && (() => { const r = rect(act.hit); return box([r[0] + act.dx, r[1] + act.dy, r[2], r[3]], true); })(), act && act.kind === 'rot' && h('span', { class: 'pill mid soft', style: { left: '50%', top: '8px' } }, T('仰角 {0}°　方位角 {1}°', Math.round(act.elev), Math.round(act.azim))),
        hover && !act && !(edit && edit.id === hover.id) && (() => { const r = rect(hover); return [box(r), h('span', { key: 'hl', class: 'pill', style: { left: Math.max(r[0], 2) + 'px', top: (r[1] >= 18 ? r[1] - 20 : r[1] + r[3] + 3) + 'px' } }, hover.title)]; })())), h(Footer)),
    cur && !editing && h(Hud, { key: 'hud' + S.serial + cur.id, hit: cur, root, paper, rect, anchor: anchor.current, done: close, sizeKey: `${W}|${H}|${w}` }), h(Toast));
}
function Header() {
  const s = spec(), d = S.doc;
  if (!d || !s) return h('div', { class: 'chead' });
  const status = S.file ? T('已儲存') : T('未儲存（Ctrl+S 儲存）'), back = S.backTo && S.backTo !== S.file && docFile(S.backTo);
  return h('div', { class: 'chead' }, h(Field, { v: d.name, on: setName, prompt: T('未命名'), c: 'title' }), h('div', { class: 'dim' }, d.name.includes(s.name) ? status : s.name + ' · ' + status),
    back && h(Btn, { small: true, icon: 'left', on: () => open(back.f) }, T('回到拼版「{0}」', back.name)), S.backToProject && h(Btn, { small: true, icon: 'left', on: () => openProject(S.backToProject) }, T('回到專案「{0}」', projectName(S.backToProject))));
}
function Footer() {
  const [ok, setOk] = useState(false);
  return h('div', { class: 'cfoot' }, h('div', { class: 'row dim' }, S.sizeText, S.busy > 0 && h(Spin, { s: 12 })),
    S.notes.length > 0 && h('div', { class: 'note' }, h('div', { class: 'mono' }, S.notes.map((n, i) => h('div', { key: i }, n))), h(IBtn, { icon: ok ? 'check' : 'copy', tip: T('複製擬合結果'), on: () => { copyText(S.notes.join('\n')); setOk(true); setTimeout(() => setOk(false), 1500); } })),
    S.renderError && h('div', { class: 'note err' }, h(Icon, { n: 'warn' }), h('span', null, S.renderError), S.renderDetail && h(Btn, { link: true, on: () => { copyText(S.renderDetail); say(T('已複製錯誤訊息')); } }, T('複製錯誤訊息'))));
}
export function Toast() {
  const t = S.toast;
  return t ? h('div', { class: 'toast', key: t.id, role: 'status' }, h('span', null, t.text), t.action && h(Btn, { small: true, on: () => { t.on(); S.toast = null; emit(); } }, t.action), h(IBtn, { icon: 'x', s: 11, on: () => { S.toast = null; emit(); }, tip: T('關閉') })) : null;
}
/** 方向鍵微調照片條：新圖還沒畫好之前，直接用照片照目前的掃描線畫在照片條的位置 */
function LiveStrip({ rect, w, h: H }) {
  const ref = useRef(null), hit = hitOf('photo'), q = geom(), p = photo();
  useEffect(() => {
    const m = hit && hit.strip, c = ref.current;
    if (!m || !q || !p || !p.w || m[3] <= m[2] || m[1] <= m[0]) return;
    const r = rect(hit), d = devicePixelRatio || 1, L = Math.hypot(q.p1.x - q.p0.x, q.p1.y - q.p0.y), u = { x: (q.p1.x - q.p0.x) / L, y: (q.p1.y - q.p0.y) / L }, n = { x: u.y, y: -u.x }, s = L / (m[3] - m[2]), a = (m[0] - m[2]) * s, b = (m[1] - m[2]) * s, hs = q.strip * p.h, sx = r[2] / (b - a), sy = r[3] / hs;
    c.width = w * d; c.height = H * d;
    const x = c.getContext('2d');
    x.scale(d, d); x.beginPath(); x.rect(...r); x.clip(); x.fillStyle = '#fff'; x.fillRect(...r); x.save();
    x.transform(u.x * sx, -n.x * sy, u.y * sx, -n.y * sy, r[0] + (-(u.x * q.p0.x + u.y * q.p0.y) - a) * sx, r[1] + (hs / 2 + n.x * q.p0.x + n.y * q.p0.y) * sy);
    x.drawImage(p.img, 0, 0, p.w, p.h); x.restore();
    x.strokeStyle = choice('scan_color') === 'white' ? '#fff' : '#FFD400'; x.beginPath(); x.moveTo(r[0] - a * sx, r[1] + r[3] / 2); x.lineTo(r[0] + (L - a) * sx, r[1] + r[3] / 2); x.stroke();
  });
  return h('canvas', { ref, class: 'live', style: { width: w + 'px', height: H + 'px' } });
}

// ── 點了之後：原地出現的小卡 ──
function Hud({ hit, root, paper, rect, anchor, done, sizeKey }) {
  const ref = useRef(null), [size, setSize] = useState([0, 0]), [pos, setPos] = useState(null), e = hit, micro = isMicrograph();
  useEffect(() => { const o = new ResizeObserver(() => setSize([ref.current.offsetWidth, ref.current.offsetHeight])); o.observe(ref.current); return () => o.disconnect(); }, []);
  useEffect(() => { if (size[0]) setPos(place()); }, [size, sizeKey, JSON.stringify(e.rect), S.showPanel]);
  const place = () => {
    const R = root.current.getBoundingClientRect(), P = paper.current && paper.current.getBoundingClientRect(), [w, k] = size;
    if (!P) return pos;
    const c = { x: P.left - R.left, y: P.top - R.top, w: P.width, h: P.height }, q = rect(e), r = { x: q[0] + c.x, y: q[1] + c.y, w: q[2], h: q[3] }, L = 12, U = 12;
    let X = R.width - (S.showPanel ? 376 : 40) - 12, Y = R.height - 12;       // 避開浮動面板；放不下時才允許疊在上面
    if (w > X - L) X = R.width - 12;
    const fit = p => [clamp(p[0], L, Math.max(L, X - w)), clamp(p[1], U, Math.max(U, Y - k))], fits = p => p[0] >= L && p[0] + w <= X && p[1] >= U && p[1] + k <= Y, midx = c.x + c.w / 2 - w / 2;
    if (e.kind === 'photo' || e.kind === 'scalebar') {                       // 照片、照片條、比例尺：先試整張圖外面，不擋住要看的東西
      const t = [[midx, c.y + c.h + 12], [c.x + c.w + 12, c.y], [c.x - 12 - w, c.y], [midx, c.y - 12 - k]].find(fits);
      if (t) return t;
    }
    if ((['panel', 'photo', 'region'].includes(e.kind) && r.w * r.h > c.w * c.h * 0.3) || e.kind === 'sub') return fit([anchor[0] + 18 + w > X ? anchor[0] - 18 - w : anchor[0] + 18, anchor[1] - 24]);
    if (['panel', 'photo', 'region', 'scalebar'].includes(e.kind)) {           // 刻度、圖例、區域、比例尺：貼在旁邊
      const t = [[r.x + r.w + 12, r.y], [r.x - 12 - w, r.y], [r.x + r.w / 2 - w / 2, r.y + r.h + 10], [r.x + r.w / 2 - w / 2, r.y - 10 - k]], over = p => p[0] < r.x + r.w && p[0] + w > r.x && p[1] < r.y + r.h && p[1] + k > r.y;
      return t.find(fits) || t.map(fit).find(p => !over(p)) || fit(t[0]);
    }
    if (r.h > r.w * 1.5) return fit([r.x + r.w + 10, r.y + r.h / 2 - k / 2]);     // 直的字（y 軸標題）：放右邊
    return fit([r.x + r.w / 2 - w / 2, r.y + r.h + 8 + k > Y ? r.y - 8 - k : r.y + r.h + 8]);
  };
  const key = e.keys[0], t = e.table, put = v => { const d = clone(table(t)); if (d.rows[e.row]) { setAt(d, e.row, e.col, v); setTable(t, d); } };
  const body = e.kind === 'text' && key ? h(InlineText, { t: e.title, v: optText(optOr(key)), on: v => setOption(key, v), done, reset: e.drag && opt(e.drag) != null ? () => setOption(e.drag, null) : null })
    : e.kind === 'cell' ? h(InlineText, { t: e.title, v: ((table(t).rows[e.row] || [])[e.col]) || '', on: put, done }) : e.kind === 'sub' ? h(SubCard, { hit: e, done }) : e.kind === 'photo' && micro ? h(MicroCard, { done })
      : e.kind === 'scalebar' ? h(ScaleBarCard, { done }) : e.kind === 'photo' ? h(PhotoCard, { hit: e, done }) : e.kind === 'region' ? h(RegionCard, { hit: e, done }) : h(HitPanel, { hit: e, done });
  return h('div', { class: 'hud', ref, style: { left: (pos ? pos[0] : 0) + 'px', top: (pos ? pos[1] : 0) + 'px', visibility: pos ? 'visible' : 'hidden' }, onkeydown: x => { if (x.key === 'Escape') { x.stopPropagation(); done(); } } }, body);
}
/** 直接打字的小條（軸標題、圖上的文字、雷達圖維度名稱） */
function InlineText({ t, v, on, done, reset }) {
  return h('div', { class: 'card inline' }, h('div', { class: 'row' }, h('div', { class: 'grow' }, h(RichField, { v, on, prompt: t, size: 14, autofocus: true, commit: done })), h(Btn, { main: true, small: true, icon: 'check', on: done, tip: T('完成 ↩') })),
    h('div', { class: 'row' }, h(FormatBar), h('span', { class: 'grow' }), reset ? h(Btn, { plain: true, small: true, icon: 'undo', on: reset, tip: T('拖過的位置不要了，放回點旁邊') }, T('回到預設位置')) : h('small', null, T('Enter 完成'))));
}
/** 點了刻度、圖例、繪圖區、白邊 */
function HitPanel({ hit, done }) {
  const s = spec(), opts = visibleOptions(hit.keys.map(k => s.options.find(o => o.key === k)).filter(Boolean));
  return h('div', { class: 'card' }, h(CardHead, { t: hit.title, done }), hit.data && hasErrorBars() && h(ErrorBars), opts.map(o => h(Control, { key: o.key, o })), hit.data && h(Btn, { icon: 'table', on: () => { S.showPanel = true; done(); emit(); } }, T('編輯數據')));
}
/** 小卡裡的一個設定：標題在左、控制在右同一行 */
function Control({ o }) {
  const v = opt(o.key), set = x => setOption(o.key, x), ch = o.choices || [], row = c => h('div', { class: 'row', title: o.help }, h('span', { class: 'grow' }, o.title), c), col = c => h('div', { class: 'optb' }, h('div', { class: 'dim' }, o.title), c);
  switch (o.kind) {
    case 'text': return col(h(RichBox, { v: optText(optOr(o.key)), on: set }));
    case 'number': return row(h(NumField, { v, on: set, prompt: o.placeholder }));
    case 'toggle': return row(h(Switch, { v: optOr(o.key) === true, on: set }));
    case 'choice': return row(h(Sel, { v: choice(o.key), items: ch.map(c => [c[0], c[1] || c[0]]), on: set, style: { maxWidth: '190px' } }));
    case 'range': return row(h(RangeFields, { v: Array.isArray(v) && v.length === 2 && v[0] != null && v[1] != null ? v : null, on: set }));
    case 'palette': return col(h(PaletteGrid, { v: choice(o.key) || 'okabe', on: set }));
    case 'mosaic': return col(h(MosaicPicker, { o }));
    case 'chips': return h('div', { class: 'row wrap' }, h('span', { class: 'grow' }, o.title), ch.map((c, i) => [i > 0 && o.sep && h('span', { class: 'dim' }, o.sep), h('button', { class: cx('chip', choice(c[0]) === 'true' && 'on'), onclick: () => setOption(c[0], choice(c[0]) !== 'true') }, c[1] || c[0])]));
    case 'cmap': return h(CmapGrid, { o, header: true });
    case 'colormode': return h(ColorMode, { o });
    case 'sbstyle': return col(h(StylePicker));
    default: return null;
  }
}
/** 點了圖上的區域名稱：改名稱、範圍，或刪掉這一區 */
function RegionCard({ hit, done }) {
  const k = hit.table || 'regions', r = hit.row || 0, f = c => h(Field, { v: cell(k, r, c), on: v => setCell(k, r, c, v), w: 64, number: true });
  return h('div', { class: 'card' }, h(CardHead, { t: T('區域'), done }), h('div', { class: 'row' }, h('span', { class: 'grow' }, T('名稱')), h('div', { style: { width: '170px' } }, h(RichBox, { v: cell(k, r, 'label'), on: v => setCell(k, r, 'label', v), cell: true, formats: 'sub' }))),
    h('div', { class: 'row' }, h('span', { class: 'grow' }, T('範圍')), f('x0'), h('span', { class: 'dim' }, '–'), f('x1')),
    h('div', { class: 'row' }, h(Btn, { plain: true, icon: 'trash', c: 'red', on: () => { done(); removeRow(k, r); } }, T('刪除這一區')), h('span', { class: 'grow' }), T('交界虛線'), h(Switch, { v: optOr('boundaries') !== false, on: v => setOption('boundaries', v) })), h('small', null, T('要重新分區，可以在「區域」按「自動判斷」')));
}
/** 點了拼版的某一格：換成別張圖、打開來改 */
function SubCard({ hit, done }) {
  const refs = figRefs(), i = hit.row || 0, cur = refs[i] || '';
  return h('div', { class: 'card' }, h(CardHead, { t: hit.title, done }), h('div', { class: 'optb' }, h('div', null, T('放哪張圖')), h(Slot, { i })), refTemplate(cur) === 'photo' && !cur.startsWith('filec:') && h(ZoomRow, { refs, i, cur }),
    docOf(cur) ? h(Btn, { icon: 'open', on: () => { done(); openFigure(cur); } }, T('打開這張圖來改')) : h('small', null, isLocal(cur) ? T('直接放入的圖片，不含比例尺和標註。') : T('這一格目前顯示範例。')));
}
/** 這一格是別格照片裡哪個框的放大：框上自動寫這一格的標號，相鄰時畫虛線連過來 */
function ZoomRow({ refs, i, cur }) {
  const zs = Array.isArray(opt('zooms')) ? opt('zooms') : [], rest = zs.filter(z => z.to !== cur), mine = zs.find(z => z.to === cur), j0 = mine ? refs.indexOf(mine.from) : -1;
  const boxes = r => { const d = docOf(r), x = d && peekDoc(d.f), a = (x && x.options.marks) || []; return a.filter(m => m.t === 'box').map((m, n) => (m.s ? T('框 {0}「{1}」', n + 1, plain(m.s)) : T('框 {0}', n + 1))); };
  const items = [], finds = [], small = isLocal(cur) || (docOf(cur) && docOf(cur).photo);
  refs.forEach((r, j) => { if (j === i) return; boxes(r).forEach((n, b) => items.push([`${j}:${b}`, T('{0} 的{1}', letter(j), n)])); if (small && docOf(r) && docOf(r).t === 'photo') finds.push([`find:${j}`, T('在 {0} 裡自動找位置（新增框）', letter(j))]); });
  const put = z => setOption('zooms', z.length ? z : null);
  const pick = async v => {
    if (!v.startsWith('find:')) { const [j, b] = v.split(':').map(Number); return put(v ? [...rest, { from: refs[j], box: b, to: cur }] : rest); }
    const j = +v.slice(5), b = await locateZoom(refs[j], cur);
    if (b === null) return say(T('在 {0} 裡找不到這一格拍的地方（可能不是同一個位置）', letter(j)));
    put([...rest, { from: refs[j], box: b, to: cur }]);
    say(T('已在 {0} 框出這一格拍的範圍', letter(j)));
  };
  return h('div', { class: 'row', title: items.length ? T('選了以後，那個框會自動寫上這一格的標號；兩格相鄰時用虛線連過來（「版面」可以關）。框上直接寫這一格的標號（例如 b）也會自動連上') : T('別格的照片裡還沒有框：選「自動找位置」，或在那張照片「標註…」用「框」圈出放大的範圍') }, h('span', { class: 'grow' }, T('放大自')),
    h(Sel, { v: j0 >= 0 ? `${j0}:${mine.box || 0}` : '', items: [['', T('不是放大圖')], items.length && null, ...items, finds.length && null, ...finds].filter(x => x !== 0), on: pick, disabled: !items.length && !finds.length, style: { maxWidth: '200px' } }));
}
