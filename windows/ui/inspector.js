// 右邊的設定面板：照範本規格自動生成——數據（表格）＋座標軸＋外觀（對照 Mac 版的 InspectorView.swift、Marks.swift 的對齊區塊）
import { Btn, context, cx, emit, h, host, IBtn, Icon, imgURL, L, menuAt, NumField, RangeFields, Seg, Sel, Switch, Spin, T, tr, TIcon, useEffect, useState, Field } from './lib.js';
import { askReset, autofill, cell, choice, confirmReset, docOf, docsOf, errorBarsOn, figureKinds, figureName, figureThumb, hasData, hasErrorBars, importPhoto, mode, openFigure, opt, optOr, optText, photoPath, pickImage, refTemplate, S, saveSetting, setCell, setErrorBars,
  setMode, setOption, setOptions, setting, spec, specOf, storeKey, table, tableOn, tableVisible, visibleOptions, IMAGE_EXTS } from './core.js';
import { BAR, chartCount, contextProject, editFigures, figRefs, folderPhotos, letter, matchFigure, optionChoices, photoCount, scopeOf, setKeep, unifyInfo } from './project.js';
import { addMicrograph, MicroBlock, POS, StylePicker } from './photo.js';
import { addPhoto, ScanBlock } from './scan.js';
import { HeadCell, TableEditor } from './table.js';
import { Rich, RichBox } from './rich.js';
import { shortSizes, sizes, weights } from './marks.js';

export function PanelHead() { return h('div', { class: 'phead' }, h('b', { class: 'grow' }, T('設定')), h(IBtn, { icon: 'right2', on: () => { S.showPanel = false; emit(); }, tip: T('隱藏設定面板 Ctrl+Alt+I') })); }
export function PanelHandle() { return h('button', { class: 'handle', title: T('顯示設定面板 Ctrl+Alt+I'), onclick: () => { S.showPanel = true; emit(); } }, h(Icon, { n: 'left2', s: 13 }), h('span', null, T('設')), h('span', null, T('定'))); }
/** 一個區塊：標題＋一張卡，標題可以點來收合（記住，下次打開還是一樣） */
export function Section({ t, right, foot, children, fold }) {
  const list = setting('collapsed', []), shut = fold && list.includes(t);
  return h('section', null, h('div', { class: cx('sh', fold && 'fold'), title: fold ? (shut ? T('展開') : T('收合')) : undefined, onclick: fold && (() => saveSetting('collapsed', shut ? list.filter(x => x !== t) : [...list, t])) }, h('b', { class: 'grow' }, t), right, fold && h(Icon, { n: shut ? 'right' : 'down', s: 11 })),
    !shut && h('div', { class: 'sb' }, children), !shut && foot && h('small', { class: 'foot' }, foot));
}
export const Row = ({ t, tip, wrap, children }) => h('div', { class: cx('opt', wrap && 'wrap'), title: tip || undefined }, h('span', { class: 'ot' }, t), h('span', { class: 'ov' }, children));

export function Inspector() {
  const s = spec();
  if (!s || !S.doc) return h('div', { class: 'panel' }, h(PanelHead), h('div', { class: 'empty' }, T('從左邊挑一個範本開始')));
  const inTable = new Set([s.modeSwitch, ...s.modes.flatMap(m => m.tables.flatMap(t => [t.toggle, ...(t.options || [])]))]);     // 有開關的表格，開關放在「數據」裡，下面不重複
  const list = visibleOptions(s.options).filter(o => !inTable.has(o.key)), secs = [...new Set(list.map(o => o.section))].filter(x => !(s.id === 'multi' && x === T('對齊') && photoCount() < 2 && chartCount() < 2));
  const ex = e => menuAt(e, [...s.examples.map(x => ({ t: tr(x.name), on: () => askReset(x) })), null, { t: T('清空表格'), danger: true, on: () => askReset(null) }], 'right');
  return h('div', { class: 'panel' }, h(PanelHead), h('div', { class: 'pbody', key: S.serial },
    h(Section, { key: 'data', t: s.id === 'multi' ? T('子圖') : T('數據'), right: h(Btn, { small: true, plain: true, icon: 'redo2', on: ex }, T('範例')) }, h(DataSection)),
    s.rowsSection && h(Section, { key: 'dims', t: s.rowsSection.title, fold: true }, h(DimensionTable, { rs: s.rowsSection })),
    secs.map(sec => h(Section, { key: sec, t: sec, fold: true }, list.filter(o => o.section === sec && !(s.id === 'multi' && o.key === 'zoom_lines' && photoCount() < 2)).map(o => h(OptionRow, { key: o.key, o })))))) ;
}

// ── 數據 ──
function DataSection() {
  const s = spec(), r = S.pendingReset, sw = s.modeSwitch && s.options.find(o => o.key === s.modeSwitch), tables = mode().tables.filter(tableVisible), id = t => S.doc.template + ':' + storeKey(t.key);
  const chips = tables.filter(t => t.toggle && !tableOn(t.toggle)).map(t => [t.key, t.title, () => { setOption(t.toggle, true); if (t.auto && !hasData(t.key)) autofill(t.key); }]);
  if (s.photo && !photoPath()) chips.push(['photo', s.photo.title, () => pickImage(s.photo.role === 'micrograph' ? addMicrograph : addPhoto)]);
  return h('div', { class: 'stack' },
    r && h('div', { class: 'warnrow blue' }, h('span', { class: 'grow' }, r.msg), h(Btn, { small: true, on: () => { S.pendingReset = null; emit(); } }, T('取消')), h(Btn, { small: true, main: true, on: confirmReset }, r.button)),
    sw && h(Row, { t: sw.title, tip: sw.help }, h(Seg, { v: choice(sw.key), items: (sw.choices || []).map(c => [c[0], c[1] || c[0]]), on: v => setOption(sw.key, v) })),
    hasErrorBars() ? h(ErrorBars) : s.modes.length > 1 && h(Row, { t: T('輸入方式') }, h(Seg, { v: S.doc.mode, items: s.modes.map(m => [m.id, m.name]), on: setMode })),
    tables.map(t => (s.figures === t.key ? h(FigureList, { key: t.key }) : t.toggle ? tableOn(t.toggle) && h('div', { key: id(t), class: 'stack' }, h(TableEditor, { s: t, onRemove: () => setOption(t.toggle, false) }), visibleOptions(s.options.filter(o => (t.options || []).includes(o.key))).map(o => h(OptionRow, { key: o.key, o })))
      : h('div', { key: id(t), class: 'stack' }, h(TableEditor, { s: t, showTitle: tables.length > 1 }), t.hideOption && h(ColumnChips, { k: t.key, o: t.hideOption })))),
    s.photo && photoPath() && h(s.photo.role === 'micrograph' ? MicroBlock : ScanBlock, { key: 'photo' + photoPath() }),
    chips.length > 0 && h('div', { class: 'row wrap', key: 'add' }, h('span', { class: 'dim' }, T('加入')), chips.map(([k, t, f]) => h('button', { key: k, class: 'addchip', title: T('加入{0}', t), onclick: f }, h(Icon, { n: 'plus', s: 11 }), t))));
}
/** 誤差棒：開關＋數據格式（輸入誤差值／輸入重複值） */
export function ErrorBars() {
  const m = S.doc.mode;
  return h('div', { class: 'stack' }, h(Row, { t: T('誤差棒') }, h(Switch, { v: errorBarsOn(), on: setErrorBars })),
    errorBarsOn() && h(Row, { t: T('輸入'), tip: T('誤差值：已算好的平均值與誤差；重複值：每次量測的數據，自動計算誤差') }, h(Seg, { v: m === 'plain' ? S.lastErrMode : m, items: spec().modes.filter(x => x.id !== 'plain').map(x => [x.id, x.name]), on: setMode })));
}
/** 要畫哪些欄（線掃的元素）：點一下關掉／打開，數據還在表格裡 */
function ColumnChips({ k, o }) {
  const cols = table(k).columns.slice(1), off = Array.isArray(opt(o)) ? opt(o) : [];
  if (cols.length < 2) return null;
  return h('div', { class: 'row wrap' }, h('span', { class: 'dim' }, T('要畫')), cols.map(c => {
    const on = !off.includes(c);
    return h('button', { key: c, class: cx('chip', on && 'solid'), title: on ? T('點一下不畫 {0}（數據還在）', c) : T('點一下畫 {0}', c), onclick: () => { const n = on ? [...off, c] : off.filter(x => x !== c); if (n.filter(x => cols.includes(x)).length < cols.length) setOption(o, n.length ? n : null); } }, h(Rich, { s: c }));
  }));
}
/** 雷達圖：每個維度的單位、範圍、越小越好 */
const yes = s => ['是', 'y', 'yes', '1', 'true', 'v', '✓'].includes(String(s).trim().toLowerCase());
function DimensionTable({ rs }) {
  const W = c => c.width || { range: 128, check: 64, number: 68, rich: 140 }[c.kind] || 100, k = rs.table, al = c => ({ number: 'right', range: 'right', check: 'center' }[c.kind] || 'left');
  const f = (r, key, w, number) => h(Field, { v: cell(k, r, key), on: v => setCell(k, r, key, v), w, number, prompt: number ? T('自動') : '' });
  return h('div', { class: 'scrollx' }, h('div', { class: 'grid' }, h('div', { class: 'tr' }, rs.columns.map(c => h(HeadCell, { key: c.title, t: c.title, w: W(c), align: al(c), help: c.help }))),
    table(k).rows.map((_, r) => h('div', { class: 'tr', key: r }, rs.columns.map(c => h('div', { key: c.title, class: 'td ' + al(c), style: { width: W(c) + 'px' } }, c.kind === 'rich' ? h(RichBox, { v: cell(k, r, c.key), on: v => setCell(k, r, c.key, v), cell: true })
      : c.kind === 'range' ? h('span', { class: 'range', title: T('空白時自動') }, f(r, c.key, 56, true), h('i', null, '–'), f(r, c.key2, 56, true)) : c.kind === 'check' ? h('input', { type: 'checkbox', checked: yes(cell(k, r, c.key)), onchange: e => setCell(k, r, c.key, e.target.checked ? '是' : '') }) : f(r, c.key, W(c), c.kind === 'number')))))));
}

// ── 一個設定項目 ──
export function OptionRow({ o }) {
  const v = optOr(o.key), set = x => setOption(o.key, x), tip = o.help, ch = o.choices || [], items = ch.map(c => [c[0], c[1] || c[0]]);
  switch (o.kind) {
    case 'text': return h(Row, { t: o.title, tip }, h(RichBox, { v: optText(v), on: set }));
    case 'number': return h(Row, { t: o.title, tip }, h(NumField, { v, on: set, prompt: o.placeholder }));
    case 'toggle': return h(Row, { t: o.title, tip }, h(Switch, { v: v === true, on: set }));
    case 'choice': return h(Row, { t: o.title, tip }, h(Sel, { v: v ?? (ch[0] || [''])[0], items, on: set }));
    case 'range': return h(Row, { t: o.title, tip }, h(RangeFields, { v: Array.isArray(v) && v.length === 2 && v[0] != null && v[1] != null ? v : null, on: set }));
    case 'palette': return h('div', { class: 'optb', title: tip }, h('div', null, o.title), h(PaletteGrid, { v: v || 'okabe', on: set }));
    case 'mosaic': return h('div', { class: 'optb', title: tip }, o.title !== o.section && h('div', null, o.title), h(MosaicPicker, { o }));
    case 'marks': return h(Row, { t: o.title, tip }, h(Seg, { v: opt('mark_lw') || 'normal', items: weights(), on: x => setOption('mark_lw', x === 'normal' ? null : x) }));
    case 'unify': return h(UnifyBlock);
    case 'chips': return h(Row, { t: o.title, tip, wrap: true }, ch.map((c, i) => [i > 0 && o.sep && h('span', { class: 'dim' }, o.sep), h('button', { class: cx('chip', choice(c[0]) === 'true' && 'on'), onclick: () => setOption(c[0], choice(c[0]) !== 'true') }, c[1] || c[0])]));
    case 'cmap': return h(CmapGrid, { o, header: true });
    case 'colormode': return h(ColorMode, { o });
    case 'sbstyle': return h('div', { class: 'optb', title: tip }, h('div', null, o.title), h(StylePicker));
    case 'panellabel': return h(PanelLabel, { items });
    default: return h(Row, { t: o.title, tip });
  }
}
export function PaletteGrid({ v, on }) {
  const p = S.palettes.find(x => x.id === v);
  return h('div', null, h('div', { class: 'pals' }, S.palettes.map(x => h('button', { key: x.id, class: x.id === v ? 'on' : '', title: x.name, onclick: () => on(x.id) }, x.colors.slice(0, 7).map(c => h('i', { style: { background: c } }))))), p && h('small', null, p.name));
}
/** 版式的小圖：「AAB;AAC」→ 格子 */
function mapsLayout(n, side) {
  const k = Math.max(1, n), a = Array.from({ length: k }, (_, i) => String.fromCharCode(i < 25 ? 66 + i : 97 + i - 25));
  if (side === 'b') { const per = k <= 5 ? k : (k + 1) >> 1, rows = Array(Math.max(1, per >> 1)).fill('A'.repeat(per)); for (let i = 0; i < k; i += per) rows.push(a.slice(i, i + per).join('').padEnd(per, '.')); return rows.join(';'); }
  const r = { 1: 1, 2: 2, 3: 3, 4: 2 }[k] || (k <= 6 ? 3 : 4), c = Math.ceil(k / r);
  return Array.from({ length: r }, (_, i) => 'A'.repeat(r) + a.slice(i * c, (i + 1) * c).join('').padEnd(c, '.')).join(';');
}
function Mosaic({ m, label }) {
  const rows = m.split(';').filter(Boolean), C = Math.max(0, ...rows.map(r => r.length)), R = rows.length, sp = {};
  if (!C) return h('svg', { viewBox: '0 0 52 34' }, h('text', { x: 26, y: 21, 'text-anchor': 'middle', class: 'mlab' }, label));
  rows.forEach((r, i) => [...r].forEach((x, j) => { if (x !== '.') { const s = sp[x]; sp[x] = s ? [Math.min(s[0], i), Math.max(s[1], i), Math.min(s[2], j), Math.max(s[3], j)] : [i, i, j, j]; } }));
  const w = (44 - 2 * (C - 1)) / C, k = (26 - 2 * (R - 1)) / R;
  return h('svg', { viewBox: '0 0 52 34' }, Object.values(sp).map(s => h('rect', { x: 4 + s[2] * (w + 2), y: 4 + s[0] * (k + 2), width: (s[3] - s[2] + 1) * (w + 2) - 2, height: (s[1] - s[0] + 1) * (k + 2) - 2, rx: 1.5 })));
}
export function MosaicPicker({ o }) {
  const cur = choice(o.key), n = figRefs().filter(r => r.trim()).length;
  return h('div', { class: 'mosaics' }, (o.choices || []).map(([id, name = id, m = '']) => {
    const dyn = id === 'maps_r' || id === 'maps_b', shown = dyn ? mapsLayout(n - 1, id === 'maps_b' ? 'b' : 'r') : m, cells = new Set(shown.replace(/[;.]/g, '')).size, fits = (!m && !dyn) || !n || (dyn ? n >= 2 : cells >= n);
    return h('button', { key: id, class: cx(cur === id && 'on', !fits && 'faded'), disabled: !fits && cur !== id, title: !fits ? T('{0}：放 {1} 張圖（現在有 {2} 張）', name, cells, n) : !dyn && m && cells > n ? T('{0}：空 {1} 格', name, cells - n) : name, onclick: () => setOption(o.key, id) }, h(Mosaic, { m: shown, label: id === 'auto' ? T('自動') : T('網格') }));
  }));
}
export function CmapGrid({ o, header }) {
  const v = choice(o.key), ch = o.choices || [], name = (ch.find(c => c[0] === v) || [])[1] || v;
  const bg = id => { const m = S.cmaps.find(x => x.id === id); if (m) return `linear-gradient(90deg,${m.colors.join(',')})`; const p = (S.palettes.find(x => x.id === choice('palette')) || S.palettes[0] || { colors: ['#888'] }).colors.slice(0, 6), w = 100 / p.length; return `linear-gradient(90deg,${p.map((c, i) => `${c} ${i * w}% ${(i + 1) * w}%`).join(',')})`; };
  return h('div', { class: 'optb', title: o.help }, header && h('div', { class: 'row' }, h('span', { class: 'grow' }, o.title), h('span', { class: 'dim' }, name)), h('div', { class: 'cmaps' }, ch.map(c => h('button', { key: c[0], class: c[0] === v ? 'on' : '', title: c[1] || c[0], onclick: () => setOption(o.key, c[0]) }, h('i', { style: { background: bg(c[0]) } })))), !header && h('small', null, name));
}
/** 「顏色」：配色／黑色／色帶；選了色帶，下面才出現色帶（記住用過的，換回來還是它） */
export function ColorMode({ o }) {
  const v = choice(o.key), m = v === 'palette' || v === 'black' ? v : 'cmap', name = { palette: T('配色'), black: T('黑色'), cmap: T('色帶') }, ch = o.choices || [];
  const set = x => { if (m === 'cmap') saveSetting('lastCmap.' + o.key, v); const b = setting('lastCmap.' + o.key); setOption(o.key, x !== 'cmap' ? x : ch.some(c => c[0] === b) ? b : (ch[0] || ['viridis'])[0]); };
  return h('div', { class: 'optb', title: o.help }, h('div', { class: 'row' }, h('span', { class: 'grow' }, o.title), h(Seg, { v: m, items: (o.colorModes || ['palette', 'black', 'cmap']).map(x => [x, name[x]]), on: set })), m === 'cmap' && h(CmapGrid, { o }));
}
function PanelLabel({ items }) {
  const st = opt('panel_style') || 'auto';
  return h('div', { class: 'stack' }, h(Row, { t: T('樣式') }, h(Sel, { v: st, items, on: v => setOption('panel_style', v) })),
    st !== 'none' && [h(Row, { key: 'p', t: T('位置'), tip: T('自動：照片的標號放在照片左上角裡面、圖表的放在格子外面') }, h(Seg, { v: opt('label_pos') || 'auto', items: [['auto', T('自動')], ['inside', T('裡面')], ['outside', T('外面')]], on: v => setOption('label_pos', v) })),
      h(Row, { key: 's', t: T('大小'), tip: T('子圖標號的大小') }, h(Seg, { v: opt('label_size') || 'normal', items: sizes(), on: v => setOption('label_size', v === 'normal' ? null : v) }))]);
}

// ── 拼版的「對齊」：圖表的座標軸；照片的標註、比例尺照多數的圖，不一樣的可以各自選 ──
function UnifyBlock() {
  const i = unifyInfo(), charts = chartCount(), bars = Object.fromEntries(BAR.map(([k]) => [k, null])), st = optionChoices('sb_style');
  const sw = (k, t, sub) => h('div', { class: 'opt', key: k }, h('span', { class: 'ot' }, t, h('small', null, sub)), h('span', { class: 'ov' }, h(Switch, { v: opt(k) !== false, on: v => setOption(k, v ? null : false) })));
  const describe = p => {
    const a = [];
    if (i.marksDiffer(p)) a.push(T('標註：線{0}、字{1}', (weights().find(x => x[0] === p.lw) || weights()[1])[1], (sizes().find(x => x[0] === p.size) || sizes()[1])[1]));
    if (i.barDiffers(p)) {
      const b = [], d = k => p.bar[k] !== i.bar[k];
      if (d('sb_style')) b.push((st.find(c => c[0] === p.bar.sb_style) || [])[1]);
      if (d('sb_pos')) b.push((POS().find(x => x[0] === p.bar.sb_pos) || [])[1]);
      if (d('sb_label')) b.push(p.bar.sb_label === false ? T('不寫數字') : T('寫數字'));
      if (d('sb_box')) b.push(p.bar.sb_box === true ? T('加底框') : T('不加底框'));
      if (d('sb_color')) b.push(T('顏色不同'));
      a.push(T('比例尺：{0}', b.filter(Boolean).join(L.comma)));
    }
    return T('原本 {0}', a.join(L.semi));
  };
  const photos = i && i.panels.length > 0 && photoCount() >= 2, diff = photos ? i.panels.filter(p => i.marksDiffer(p) || i.barDiffers(p)) : [];
  return h('div', { class: 'stack' }, charts >= 2 && sw('align_charts', T('座標軸對齊'), T('對齊各張圖表的座標軸和軸標題')),
    photos && [charts >= 2 && h('hr', { key: 'hr' }), i.panels.some(p => p.marks) && h(Row, { key: 'm', t: T('標註'), wrap: true }, !i.marksAuto && h(IBtn, { icon: 'undo', on: () => setOptions({ mark_lw: null, mark_size: null }), tip: T('標註改回自動（照多數的照片）') }), h(Seg, { v: i.lw, items: weights(), on: v => setOption('mark_lw', v) }), h(Seg, { v: i.size, items: shortSizes(), on: v => setOption('mark_size', v) })),
      i.panels.some(p => p.hasBar) && [h(Row, { key: 'b', t: T('比例尺'), wrap: true }, !i.barAuto && h(IBtn, { icon: 'undo', on: () => setOptions(bars), tip: T('比例尺改回自動（照多數的照片）') }), h(Sel, { v: i.bar.sb_style, items: st.map(c => [c[0], c[1] || c[0]]), on: v => setOption('sb_style', v) }), h(Sel, { v: i.bar.sb_pos, items: POS().reverse(), on: v => setOption('sb_pos', v) })), sw('sb_match', T('同倍率同長度'), T('倍率相同的照片使用同樣的比例尺'))],
      h('small', { key: 'auto' }, i.marksAuto && i.barAuto ? T('依多數照片自動設定') : T('已自訂，↺ 可改回自動')),
      diff.length > 0 && h('small', { key: 'dh' }, h('b', null, T('和拼版不同的照片'))),
      diff.map(p => h('div', { key: p.ref, class: 'diff' }, h('div', { class: 'row' }, h('b', { class: 'dim' }, p.letter), h('span', { class: 'cut' }, p.name)), h('small', { class: 'orange' }, describe(p)),
        h('div', { class: 'row wrap' }, h(Seg, { v: i.keep.has(p.ref) ? 'keep' : 'follow', items: [['follow', T('跟著拼版')], ['keep', T('維持原本')]], on: v => setKeep(p.ref, v === 'keep') }), h(Btn, { small: true, on: () => matchFigure(p, i), tip: T('把原圖的標註和比例尺也改成和拼版一樣') }, T('原圖也改成一樣')))))]);
}

// ── 拼版：每一格放哪張圖 ──
const typeName = ref => (ref.startsWith('filec:') ? T('圖表') : (specOf(refTemplate(ref) || 'photo') || { name: refTemplate(ref) }).name);
const FigIcon = ({ r }) => (r.startsWith('filec:') ? h(Icon, { n: 'chart' }) : r.startsWith('file:') ? h(Icon, { n: 'photo' }) : h(TIcon, { t: refTemplate(r) || 'photo', dim: r.startsWith('tpl:') || !r }));
export function slotContext(i, library) {
  const cur = figRefs()[i] || '', local = cur.startsWith('filec:'), t = local ? null : refTemplate(cur), chart = local || !(t === 'photo' || t === 'linescan'), e = contextProject();
  const all = local ? figureKinds().charts.flatMap(s => docsOf(s.id)) : docsOf(t || 'photo'), set = e && scopeOf(e.p), docs = e ? all.filter(d => set.has(d.ref)) : all, isDoc = /^(id|doc):/.test(cur), missing = isDoc && !docOf(cur);
  return { cur, t, chart, all, docs, e, isDoc, missing, lib: !!e && (library || (isDoc && !docs.some(d => d.ref === cur))), empty: !cur || cur.startsWith('tpl:'), folder: !chart && e && e.p.folder ? folderPhotos(e.p.folder) : [], name: missing ? T('找不到：{0}', figureName(cur)) : figureName(cur) };
}
export function Slot({ i }) {
  const [pane, setPane] = useState(null), [library, setLib] = useState(false), c = slotContext(i, library), chip = (id, tip, kids) => h('button', { class: cx('slot', pane === id && 'on'), title: tip, onclick: () => setPane(pane === id ? null : id) }, kids);
  return h('div', { class: 'grow slotw' }, h('div', { class: 'row' }, chip('types', T('種類（點一下換）'), [h(FigIcon, { r: c.cur }), !c.lib && h('span', { class: 'dim' }, typeName(c.cur))]),
    chip('figures', c.lib ? T('換回專案的圖') : c.empty ? T('選圖') : T('換一張圖'), [h(Icon, { n: !c.e ? 'stack' : c.e.p.kind === 'collection' ? 'books' : 'doc', c: c.empty && 'faint' }), !c.lib && h('span', { class: cx('cut', c.empty && 'faint', c.missing && 'red') }, c.empty ? (c.e ? c.e.name : T('圖庫')) : c.name)]),
    c.lib && chip('library', T('從整個圖庫選'), c.isDoc ? [h(Icon, { n: 'stack' }), h('span', { class: cx('cut', c.missing && 'red') }, c.name)] : [h(Icon, { n: 'dash', c: 'faint' }), h('span', { style: { width: '28px' } })])),
  pane === 'types' && h(TypeGrid, { i, cur: c.cur, done: () => setPane(null) }), (pane === 'figures' || pane === 'library') && h(FigurePicker, { i, c, all: pane === 'library', done: () => setPane(null), setLib, setPane }));
}
function FigureList() {
  const refs = figRefs();
  return h('div', { class: 'stack figs' }, refs.map((r, i) => h('div', { key: i, class: 'row top', oncontextmenu: e => context(e, [{ t: T('往前移'), off: !i, on: () => editFigures(a => a.splice(i - 1, 0, a.splice(i, 1)[0])) }, { t: T('往後移'), off: i === refs.length - 1, on: () => editFigures(a => a.splice(i + 1, 0, a.splice(i, 1)[0])) }]) },
    h('b', { class: 'dim lt' }, letter(i)), h(Slot, { i }), docOf(r) && h(IBtn, { icon: 'open', on: () => openFigure(r), tip: T('打開這張圖來改（改完存檔，拼版會跟著更新）') }), h(IBtn, { icon: 'minusc', c: 'faint', on: () => editFigures(a => a.splice(i, 1)), tip: T('拿掉這一格') }))),
  h('div', null, h(Btn, { link: true, on: () => editFigures(a => a.push('tpl:photo')), tip: T('沒選圖的格子先畫範例；也可以從圖庫或檔案總管把圖拖到畫布上，右鍵調整順序') }, T('＋ 新增子圖'))));
}
function TypeGrid({ i, cur, done }) {
  const k = figureKinds(), now = cur.startsWith('filec:') ? '' : refTemplate(cur) || '';
  return h('div', { class: 'types' }, [...k.photos, ...k.charts].map(s => h('button', { key: s.id, class: s.id === now ? 'on' : '', onclick: () => { if (s.id !== now) editFigures(a => { a[i] = 'tpl:' + s.id; }); done(); } }, h(TIcon, { t: s.id }), h('span', { class: 'cut' }, s.name))));
}
/** 一張圖的小縮圖 */
export function Thumb({ r, get = figureThumb, sig = '' }) {
  const [u, setU] = useState(undefined), d = docOf(r), key = `${r}|${d ? d.mt : ''}|${sig}`;
  useEffect(() => { let on = true; Promise.resolve(get(r)).then(x => on && setU(x || null), () => on && setU(null)); return () => { on = false; }; }, [key]);
  return h('span', { class: 'thumb' }, u ? h('img', { src: u, loading: 'lazy', draggable: 'false' }) : u === undefined ? h(Spin) : h(Icon, { n: 'warn', c: 'faint' }));
}
function FigurePicker({ i, c, all, done, setLib, setPane }) {
  const grid = setting('figurePickerMode', 'grid') === 'grid', items = all || !c.e ? c.all : c.docs, type = typeName(c.cur), set = (v, lib) => { setLib(!!lib); editFigures(a => { a[i] = v; }); done(); }, base = c.chart ? 'filec:' : 'file:';
  const photo = async f => { const rel = await importPhoto(f.path); if (rel) set('file:' + rel); };
  const local = async () => {
    const p = await host('openFile', { title: c.chart ? T('選一張圖（其他軟體做好的圖表、示意圖），原樣放進拼版') : T('選一張圖片（不加比例尺、不裁，原樣放進拼版）'), kind: T('圖片'), exts: [...IMAGE_EXTS, 'pdf', 'svg'], key: 'image', dir: c.e && c.e.p.folder }), rel = p && await importPhoto(p);
    if (rel) set(base + rel);
  };
  const blank = () => set('tpl:' + (c.t || 'photo'));
  const tile = (key, name, on, thumb, sel) => h('button', { key, class: cx('ftile', sel && 'on'), title: name, onclick: on }, thumb, h('span', { class: 'cut' }, name)), row = (key, name, on, sel, dim) => h('button', { key, class: cx('frow', sel && 'on'), onclick: on }, h('span', { class: cx('cut grow', dim && 'dim') }, name), sel && h(Icon, { n: 'check', s: 12 }));
  return h('div', { class: 'picker' }, h('div', { class: 'row' }, h('small', { class: 'grow cut' }, all || !c.e ? T('圖庫裡的{0}', type) : T('「{0}」的{1}', c.e.name, type)), h(Seg, { v: grid ? 'grid' : 'list', items: [['grid', h(Icon, { n: 'grid', s: 13 }), T('看縮圖')], ['list', h(Icon, { n: 'list', s: 13 }), T('看名稱')]], on: v => saveSetting('figurePickerMode', v) })),
    grid ? h('div', { class: 'ftiles' }, !all && tile('ex', T('範例'), blank, h('span', { class: 'thumb dashed' }), c.empty), items.map(d => tile(d.ref, d.name, () => set(d.ref, all), h(Thumb, { r: d.ref }), d.ref === c.cur)), !all && c.folder.map(f => tile(f.path, f.rel, () => photo(f), h('span', { class: 'thumb' }, h('img', { src: imgURL(f.path, 160), loading: 'lazy' })))))
      : h('div', { class: 'frows' }, !all && row('ex', T('範例（空白）'), blank, c.empty, true), items.map(d => row(d.ref, d.name, () => set(d.ref, all), d.ref === c.cur)), !all && c.folder.length > 0 && [h('small', { key: 'h' }, T('素材：') + c.e.p.folder.split(/[\\/]/).pop()), c.folder.map(f => row(f.path, f.rel, () => photo(f)))]),
    !items.length && (all || !c.folder.length) && h('small', null, all ? T('圖庫裡還沒有這一種的圖') : T('這裡還沒有這一種的圖')),
    !all && [c.e && [h('hr', { key: 'a' }), h('button', { key: 'b', class: 'frow', onclick: () => { setLib(true); setPane('library'); } }, h(Icon, { n: 'stack' }), T('圖庫文件…'))], h('hr', { key: 'c' }), h('button', { key: 'd', class: 'frow', onclick: local }, h(Icon, { n: 'folder' }), T('本機圖片…'))]);
}
