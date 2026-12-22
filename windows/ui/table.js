// 像 Excel 的表格編輯＋匯入時的欄位對應（對照 Mac 版的 TableEditor.swift、GridCell.swift）
import { Btn, Check, clone, cx, context, h, host, IBtn, num, g, Sel, Seg, Spin, T, useEffect, useRef, useState } from './lib.js';
import { applyPendingLinescan, autofill, autoRanges, groupNames, hasData, marker, mode, opt, readTable, recognize, S, say, setAt, setMarker, setTable, spec, storeKey, symbols, table, dropped } from './core.js';
import { Rich, RichBox } from './rich.js';

// ── 一格：點一下選起來、再點或直接打字就輸入；方向鍵、Tab、Enter 在格子之間移動 ──
const isIdx = t => /\d/.test(t) && /^[\d\-− ,]+$/.test(t);
const hklShow = s => { const t = String(s).trim(); return isIdx(t) ? '(' + t.replace(/[-−]+(\D*)(\d)/g, '$1$2\u0305').replace(/[-−]/g, '') + ')' : t; };
const hklRaw = s => { const t = String(s).trim(), m = t.match(/^\((.*)\)$/); return m && isIdx(m[1]) ? m[1] : t; };
function Cell({ v, on, nav, r, c, w, number, hkl, prompt, bold, menu }) {
  const [edit, setEdit] = useState(null), start = useRef('');
  const el = (a, b) => nav.root.current && nav.root.current.querySelector(`input[data-r="${a}"][data-c="${b}"]`);
  const go = (a, b) => { const x = el(a, b); if (x) { x.focus(); x.select(); return true; } return false; };
  const step = (dr, dc, wrap) => {
    let i = nav.rows.indexOf(r) + dr, j = nav.cols.indexOf(c) + dc;
    if (wrap && j >= nav.cols.length) { j = 0; i++; }
    if (wrap && j < 0) { j = nav.cols.length - 1; i--; }
    return go(nav.rows[i], nav.cols[j]);
  };
  const key = e => {
    if (e.isComposing) return;
    const t = e.target, all = t.selectionStart === 0 && t.selectionEnd === t.value.length, mv = (a, b, wrap) => { if (step(a, b, wrap)) e.preventDefault(); };
    if (e.key === 'ArrowUp') mv(-1, 0); else if (e.key === 'ArrowDown') mv(1, 0);
    else if (e.key === 'ArrowLeft' && !e.shiftKey && (t.value === '' || (t.selectionStart === 0 && t.selectionEnd === 0))) mv(0, -1);
    else if (e.key === 'ArrowRight' && !e.shiftKey && (t.value === '' || (t.selectionStart === t.value.length))) { if (!(all && t.value)) mv(0, 1); } else if (e.key === 'Tab') { if (step(0, e.shiftKey ? -1 : 1, true)) e.preventDefault(); } else if (e.key === 'Enter') {
      e.preventDefault();
      if (e.shiftKey) return void step(-1, 0);
      if (!step(1, 0) && nav.grow && r >= 0) { const at = nav.grow(); requestAnimationFrame(() => go(at, c)); }
    } else if (e.key === 'Escape') { e.stopPropagation(); on(start.current); setEdit(start.current); t.blur(); }
  };
  const shown = hkl ? hklShow(v) : v;
  return h('input', { class: cx('cell', (number || hkl) && 'num', hkl && edit === null && 'hkl', bold && 'bold'), style: { width: w + 'px' }, 'data-r': r, 'data-c': c, value: edit ?? shown, placeholder: prompt, spellcheck: 'false', title: shown && shown.length * 7 > w ? shown : undefined,
    onfocus: e => { const x = hkl ? hklRaw(v) : v; start.current = x; setEdit(x); const t = e.target; requestAnimationFrame(() => document.activeElement === t && t.select()); }, onblur: () => setEdit(null), oninput: e => { setEdit(e.target.value); on(e.target.value); }, onkeydown: key, oncontextmenu: menu });
}
export const HeadCell = ({ t, w, align, help, menu }) => h('div', { class: 'th', style: { width: w + 'px', textAlign: align }, title: help || undefined, oncontextmenu: menu }, h(Rich, { s: t }));

const PREVIEW = 8;
export function symbolMenu(o, name) { const cur = marker(o, name); return { t: T('符號'), sub: [{ t: T('自動'), check: !cur, on: () => setMarker(o, name, null) }, null, ...symbols().map(([c, n]) => ({ t: n, check: cur === c, on: () => setMarker(o, name, c) }))] }; }
export function TableEditor({ s, showTitle, onRemove }) {
  const [incoming, setIncoming] = useState(null), [tab, setTab] = useState(null), [rename, setRename] = useState(null), [draft, setDraft] = useState(''), [del, setDel] = useState(null), [ask, setAsk] = useState(false), [over, setOver] = useState(false), root = useRef(null);
  const data = table(s.key), specKeys = s.columns.map(c => c.key || ''), hidden = s.hidden || [], defs = (spec().defaults.tables[storeKey(s.key)] || {}).columns, keys = data.columns.length ? data.columns : defs || specKeys, gi = s.group ? keys.indexOf(s.group.key) : -1;
  const resolve = t => { if (!t.startsWith('$')) return t; const [k, d] = t.slice(1).split(/\|(.*)/s), v = opt(k); return (typeof v === 'string' && v.replace(/\n/g, ' ')) || d || k; };
  const cols = [];
  for (const c of s.columns) { const i = keys.indexOf(c.key); if (i >= 0 && i !== gi) cols.push({ i, title: resolve(c.title), kind: c.kind, w: c.width || { number: 68, hkl: 68, rich: 170 }[c.kind] || 100, format: c.format, key: c.key, pick: c.kind === 'pick' && c.source, number: c.kind === 'number' }); }
  if (s.extra) keys.forEach((k, i) => { if (!specKeys.includes(k) && !hidden.includes(k) && i !== gi) cols.push({ i, title: k, kind: s.extra.kind, w: s.extra.kind === 'number' ? 68 : 100, number: s.extra.kind === 'number', edit: s.extra.editableHeader, extra: true, key: k }); });
  const groups = groupNames(s), cur = groups.includes(tab) ? tab : groups[0], rows = data.rows.map((_, i) => i).filter(i => gi < 0 || (data.rows[i][gi] || '') === (cur || ''));
  const cut = s.bulk && rows.length > PREVIEW + 4, shown = cut ? rows.slice(0, PREVIEW) : rows, val = (r, c) => (data.rows[r] && data.rows[r][c.i]) || '';

  const full = () => {
    const t = clone(table(s.key));
    if (!t.columns.length) t.columns = [...keys];
    for (const k of specKeys) if (k && !t.columns.includes(k)) { t.columns.push(k); t.rows.forEach(r => { while (r.length < t.columns.length) r.push(''); }); }
    return t;
  };
  const edit = f => { const t = full(); const r = f(t); if (r !== false) setTable(s.key, t); return r; };
  const put = (r, c, v) => edit(t => { if (!t.rows[r]) return false; setAt(t, r, t.columns.indexOf(c.key) >= 0 ? t.columns.indexOf(c.key) : c.i, v); });
  const nextName = () => {
    const p = s.group.prefix;
    if (s.group.next === 'number') { let n = Math.max(0, ...groups.map(x => parseInt(x.replace(p, ''), 10) || 0)) + 1; while (groups.includes(p + n)) n++; return p + n; }
    for (const c of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') if (!groups.includes(p + c)) return p + c;
    let n = groups.length + 1; while (groups.includes(p + n)) n++; return p + n;
  };
  const addRow = () => {
    let at = 0;
    edit(t => {
      const row = t.columns.map(() => ''), k = s.group ? t.columns.indexOf(s.group.key) : -1;
      at = t.rows.length;
      if (k >= 0) { const n = cur || nextName(); row[k] = n; for (let i = t.rows.length - 1; i >= 0; i--) if (t.rows[i][k] === n) { at = i + 1; break; } setTab(n); }
      t.rows.splice(at, 0, row);
    });
    return at;
  };
  const addCol = () => edit(t => { const x = s.extra; let n = t.columns.filter(c => !specKeys.includes(c) && !hidden.includes(c)).length + 1; while (t.columns.includes(x.prefix + n)) n++; t.columns.push(x.prefix + n); t.rows.forEach(r => { while (r.length < t.columns.length) r.push(''); }); });
  const dropCol = i => edit(t => { t.columns.splice(i, 1); t.rows.forEach(r => r.splice(i, 1)); });
  const addGroup = () => {
    const name = nextName();
    edit(t => {
      const k = t.columns.indexOf(s.group.key), copy = (s.group.copy || []).map(c => t.columns.indexOf(c)).filter(i => i >= 0), mk = r => { const row = t.columns.map(() => ''); if (r) for (const i of copy) row[i] = r[i] || ''; row[k] = name; return row; };
      t.rows.push(...(copy.length && rows.length ? rows.map(r => mk(t.rows[r])) : [mk()]));
    });
    setTab(name);
  };
  const commit = () => {
    const n = draft.trim(), old = rename;
    setRename(null);
    if (!n || n === old || groups.includes(n) || gi < 0) return;
    edit(t => { t.rows.forEach(r => { if (r[gi] === old) r[gi] = n; }); });
    setTab(n);
  };
  /** 匯入的結果：整張換掉，或（沒有對應分組欄時）只換掉目前這一組 */
  const apply = (nw, only) => {
    autoRanges();
    const t = full(), cs = [...nw.columns];
    for (const c of t.columns) if (!cs.includes(c) && (!s.extra || specKeys.includes(c) || hidden.includes(c))) cs.push(c);
    const remap = (row, from, to) => to.map(c => { const i = from.indexOf(c); return i >= 0 ? row[i] || '' : ''; });
    const add = nw.rows.map(r => remap(r, nw.columns, cs)), k = specKeys[0], ki = cs.indexOf(k), oi = t.columns.indexOf(k);
    if (hidden.length && ki >= 0 && oi >= 0) for (const row of add) {          // 雷達圖：同名的維度保留原本的顯示名稱、範圍、越小越好
      const old = t.rows.find(r => r[oi] === row[ki]);
      if (old) for (const c of hidden) { const a = cs.indexOf(c), b = t.columns.indexOf(c); if (a >= 0 && b >= 0 && !row[a]) row[a] = old[b] || ''; }
    }
    const gk = s.group && cs.indexOf(s.group.key);
    if (only == null || !s.group || gk < 0) setTable(s.key, { columns: cs, rows: add }); else {
      const all = [...cs, ...t.columns.filter(c => !cs.includes(c))], old = t.rows.map(r => remap(r, t.columns, all)), at = old.findIndex(r => r[gk] === only), rest = old.filter(r => r[gk] !== only);
      rest.splice(at < 0 ? rest.length : Math.min(at, rest.length), 0, ...nw.rows.map(r => remap(r, nw.columns, all)));
      setTable(s.key, { columns: all, rows: rest });
      setTab(only);
    }
    applyPendingLinescan();
  };
  const file = async p => { const t = await readTable({ path: p }); if (t) setIncoming(t); };
  const pickFile = async () => { const p = await host('openFile', { title: T('選擇 CSV、Excel、.xy 或 .txt'), kind: T('數據'), exts: ['csv', 'xlsx', 'xls', 'xy', 'txt', 'dat', 'tsv', 'asc', 'prn'], key: 'data' }); if (p) file(p); };
  const paste = async () => {
    const c = await host('clipboard');
    const text = c ? c.text : await navigator.clipboard.readText().catch(() => '');
    if (text) { const t = await readTable({ text }); if (t) setIncoming(t); } else if (c && c.image) { const t = await recognize(c.image); if (t) setIncoming(t); } else say(T('剪貼簿是空的'));
  };
  const snap = async () => { const p = await host('snip'); if (p) { const t = await recognize(p); if (t) setIncoming(t); } };
  const first = mode().tables[0].key === s.key;
  useEffect(() => {                                    // 選單／快捷鍵的匯入、貼上、識圖：交給這一頁的第一張表
    const c = S.tableCommand;
    if (!first || !c) return;
    S.tableCommand = null;
    if (c.action === 'file') c.path ? file(c.path) : pickFile(); else c.action === 'paste' ? paste() : snap();
  });
  if (incoming) return h('div', { class: 'table' }, h(ImportPanel, { raw: incoming, s, titles: s.columns.map(c => resolve(c.title)), group: cur, done: (r, only) => { if (r) apply(r, only); setIncoming(null); } }));

  const nav = { root, rows: [...(cols.some(c => c.edit) ? [-1] : []), ...shown], cols: cols.filter(c => c.kind !== 'rich' && !c.pick).map(c => c.i), grow: cut ? null : addRow };
  const cell = (r, c) => {
    const v = val(r, c), menu = s.markers && s.markers.by === c.key && v ? e => context(e, [symbolMenu(s.markers.option, v)]) : undefined;
    if (c.kind === 'rich') return h('div', { style: { width: c.w + 'px' }, oncontextmenu: menu }, h(RichBox, { v, on: x => put(r, c, x), cell: true, formats: c.format }));
    if (c.pick) { const names = groupNames(mode().tables.find(t => t.key === c.pick) || {  key: c.pick }); return h(Sel, { v, style: { width: c.w + 'px' }, items: [['', T('最上面那條')], ...names.map(n => [n, n]), ...(v && !names.includes(v) ? [[v, T('找不到：') + v]] : [])], on: x => put(r, c, x) }); }
    return h(Cell, { v, on: x => put(r, c, x), nav, r, c: c.i, w: c.w, number: c.number, hkl: c.kind === 'hkl', menu });
  };
  const xi = keys.indexOf('x'), xs = cut && xi >= 0 ? rows.map(r => num(data.rows[r][xi])).filter(x => x !== null) : [], n = rows.length.toLocaleString();
  const sum = xs.length ? T('共 {0} 列，X 軸 {1} – {2}', n, g(xs.reduce((a, b) => Math.min(a, b))), g(xs.reduce((a, b) => Math.max(a, b)))) : T('共 {0} 列', n);
  return h('div', { class: cx('table', over && 'over'), ref: root, ondragover: e => { if ([...e.dataTransfer.types].includes('Files')) { e.preventDefault(); e.stopPropagation(); setOver(true); } }, ondragleave: e => { if (!e.currentTarget.contains(e.relatedTarget)) setOver(false); },
    ondrop: async e => { if (!e.dataTransfer.files.length) return; e.preventDefault(); e.stopPropagation(); setOver(false); const p = await dropped(e); if (p[0]) file(p[0]); } },
  h('div', { class: 'row' }, (showTitle || onRemove) && h('b', null, s.title), h('span', { class: 'grow' }), s.auto ? (ask ? [h('span', null, T('取代目前的{0}？', s.title)), h(Btn, { small: true, on: () => setAsk(false) }, T('取消')), h(Btn, { small: true, main: true, on: () => { setAsk(false); autofill(s.key); } }, T('取代'))]
    : h(Btn, { small: true, on: () => (hasData(s.key) ? setAsk(true) : autofill(s.key)), tip: T('照上面的線掃數據，在成分變化明顯的地方分區；之後可以自己改名稱和邊界') }, T('自動判斷')))
    : [h(Btn, { small: true, disabled: S.ocrBusy, on: pickFile, tip: T('CSV、Excel、.xy、.txt（也可以直接拖進表格）　Ctrl+Shift+I') }, T('匯入…')), h(Btn, { small: true, disabled: S.ocrBusy, on: paste, tip: T('在 Excel、Origin 選好儲存格按 Ctrl+C，再按這裡；剪貼簿裡是表格截圖也可以　Ctrl+Shift+V') }, T('貼上')),
      h(Btn, { small: true, disabled: S.ocrBusy, on: snap, tip: T('框選螢幕上的表格（例如 Excel），自動識別數據　Ctrl+Shift+O') }, T('識圖'))],
  onRemove && h(IBtn, { icon: 'xc', on: onRemove, tip: T('移除{0}（數據會留著，再加入就回來）', s.title) })),
  S.ocrBusy && first && h('div', { class: 'row dim' }, h(Spin), T('識圖中…')),
  s.group && h('div', { class: 'tabs' }, groups.map(name => (rename === name ? h('input', { key: '=' + name, class: 'field', style: { width: '120px' }, value: draft, autofocus: 'all', oninput: e => setDraft(e.target.value), onblur: commit, onkeydown: e => { if (e.key === 'Enter' && !e.isComposing) commit(); if (e.key === 'Escape') { e.stopPropagation(); setRename(null); } } })
    : h('button', { key: name, class: cx('tab', name === cur && 'on'), title: name === cur ? T('再點一下可改名') : name, onclick: () => { if (name === cur) { setDraft(name); setRename(name); } else { setTab(name); setRename(null); } },
      oncontextmenu: e => context(e, [{ t: T('改名'), on: () => { setDraft(name); setRename(name); } }, s.markers && s.markers.by === 'group' && symbolMenu(s.markers.option, name), null, { t: T('刪除…'), danger: true, on: () => setDel(name) }]) },
    s.markers && s.markers.by === 'group' && marker(s.markers.option, name) ? (symbols().find(x => x[0] === marker(s.markers.option, name)) || ['', ''])[1][0] + ' ' + name : name))), h(IBtn, { key: '+', icon: 'plus', on: addGroup, tip: T('新增') })),
  del && h('div', { class: 'warnrow' }, h('span', { class: 'grow' }, T('刪除「{0}」（{1} 列）？', del, data.rows.filter(r => r[gi] === del).length)), h(Btn, { small: true, on: () => setDel(null) }, T('取消')), h(Btn, { small: true, danger: true, on: () => { edit(t => { t.rows = t.rows.filter(r => r[gi] !== del); }); setDel(null); setTab(null); } }, T('刪除'))),
  h('div', { class: 'scrollx' }, h('div', { class: 'grid', key: cur || '' }, h('div', { class: 'tr', key: 'h' }, cols.map(c => {
    const menu = c.extra ? e => context(e, [{ t: T('刪除這一欄'), danger: true, on: () => dropCol(c.i) }]) : undefined;
    return c.edit ? h(Cell, { key: c.i, v: c.title, on: v => edit(t => { t.columns[c.i] = v; }), nav, r: -1, c: c.i, w: c.w, number: c.number, bold: true, prompt: T('名稱'), menu }) : h(HeadCell, { key: c.i, t: c.title, w: c.w, align: c.kind === 'hkl' ? 'center' : c.number ? 'right' : 'left', menu });
  })), shown.map((r, i) => h('div', { class: 'tr', key: i }, cols.map(c => h('div', { key: c.i }, cell(r, c))), h(IBtn, { icon: 'minusc', s: 14, c: 'faint', on: () => edit(t => { t.rows.splice(r, 1); }), tip: T('刪除這一列') }))))),
  cut && h('small', null, T('{0}。要更換數據，請用匯入或貼上。', sum)),
  h('div', { class: 'row' }, !cut && h(Btn, { link: true, on: addRow }, T('＋ 新增一列')), s.extra && h(Btn, { link: true, on: addCol }, s.extra.addTitle)));
}

// ── 匯入時：看前幾列、指定每一欄對應到哪（就在表格原本的位置，不另開視窗）──
const isNum = s => num(String(s).replace(/%/g, '')) !== null;
const isErr = t => { const l = t.toLowerCase(); return ['誤差', '误差', '標準差', '标准差', '±', '偏差'].some(x => l.includes(x)) || /(^|[^a-z])(sd|s\.d\.|std|stdev|sem|se|err|error)([^a-z]|$)/.test(l); };
function ImportPanel({ raw, s, titles, group, done }) {
  const n = s.columns.length, src = Math.max(0, ...raw.rows.map(r => r.length)), ix = f => { const i = s.columns.findIndex(f); return i < 0 ? null : i; };
  const gc = s.group ? ix(c => c.key === s.group.key) : null, vi = ix(c => c.key === 'value' || c.key === 'y'), ei = ix(c => c.key === 'error'), xi = gc === null ? null : ix((c, i) => i !== gc && i !== vi && i !== ei), can = gc !== null && !s.extra && vi !== null && xi !== null;
  const guess = () => {                               // 第一列文字比第二列多 → 當作欄名；能判斷是寬表就選「每欄一組」
    const texts = r => r.filter(x => x && !isNum(x)).length, head = raw.rows.length >= 2 && texts(raw.rows[0]) > texts(raw.rows[1]), body = head ? raw.rows.slice(1) : raw.rows, first = body[0] || [], map = Array(n).fill(-1);
    let next = 0;
    for (let c = 0; c < n; c++) {
      if (c === gc) { if (first[0] && !isNum(first[0]) && (!can || (first.length > 1 && !isNum(first[1])))) { map[c] = 0; next = 1; } continue; }
      map[c] = next < src ? next : -1; next++;
    }
    const o = { head, map, wide: false, x: 0, on: [], err: {} };
    if (!can) return o;
    const name = i => (head && raw.rows[0][i]) || '', nums = [...Array(src).keys()].filter(i => { const v = body.map(r => r[i]).filter(Boolean); return i && v.length && v.filter(isNum).length * 10 >= v.length * 7; }), errs = nums.filter(i => isErr(name(i)));
    o.on = nums.filter(i => !errs.includes(i));
    if (ei !== null) for (const e of errs) { const v = o.on.filter(i => i < e).pop(); if (v !== undefined && o.err[v] === undefined) o.err[v] = e; }
    o.wide = o.on.length >= 2 && !(!head && ei !== null && nums.length === 2);
    return o;
  };
  const [o, setO] = useState(guess), up = kv => setO({ ...o, ...kv }), body = o.head ? raw.rows.slice(1) : raw.rows, hd = i => (o.head && raw.rows[0] && raw.rows[0][i]) || '', letter = i => (i < 26 ? String.fromCharCode(65 + i) : String(i + 1)), name = i => T('{0} 欄：{1}', letter(i), hd(i)).replace(/[：:]\s*$/, ''), all = [...Array(src).keys()];
  const commit = () => {
    const keys = s.columns.map(c => c.key || '');
    if (o.wide) {                                     // 每欄一組 → 一列一筆：每一欄的每個數值變成一列（組名＝欄名）
      const rows = [], used = new Set();
      [...o.on].sort((a, b) => a - b).forEach((c, k) => {
        let nm = hd(c).trim();
        if (!nm || used.has(nm)) nm = s.group.prefix + letter(k);
        used.add(nm);
        for (const r of body) { if (!r[c]) continue; const out = keys.map(() => ''); out[gc] = nm; out[xi] = r[o.x] || ''; out[vi] = r[c]; if (ei !== null && o.err[c] !== undefined) out[ei] = r[o.err[c]] || ''; rows.push(out); }
      });
      return done({ columns: keys, rows }, null);
    }
    const used = new Set(o.map.filter(i => i >= 0)), rest = s.extra ? all.filter(i => !used.has(i)) : [], g0 = group || 'Sample A';
    const cols = [...keys, ...rest.map((i, k) => (s.extra.editableHeader && hd(i) ? hd(i) : s.extra.prefix + (k + 1)))];
    const rows = body.map(r => [...o.map, ...rest].map(i => (i >= 0 && r[i]) || '')).filter(r => r.some((x, i) => i !== gc && x)).map(r => { if (gc !== null && o.map[gc] < 0) r[gc] = g0; return r; });
    done({ columns: cols, rows }, gc !== null && o.map[gc] < 0 ? g0 : null);
  };
  return h('div', { class: 'import' }, h('div', { class: 'row' }, h('b', { class: 'grow' }, T('匯入')), h('span', { class: 'dim' }, T('{0} 列 × {1} 欄', raw.rows.length, src))),
    h('div', { class: 'peek' }, h('table', null, raw.rows.slice(0, 6).map((r, i) => h('tr', { class: i === 0 && o.head ? 'dim' : '' }, r.map(v => h('td', null, v)))))),
    raw.note && h('div', { class: 'warnrow' }, h('span', { class: 'grow' }, raw.note)),
    h(Check, { v: o.head, on: v => up({ head: v }) }, T('第一列是欄名')),
    can && h('div', { class: 'row wrap', title: T('每欄一組：第一欄是 x，後面每一欄是一組數據（例如 Sample A、Sample B），各自成為一個標籤頁') }, h('span', { class: 'grow' }, T('排列')), h(Seg, { v: o.wide, items: [[false, T('一列一筆')], [true, T('每欄一組')]], on: v => up({ wide: v }) })),
    o.wide ? h('div', { class: 'map' }, h('div', { class: 'row' }, h('span', { class: 'grow' }, h(Rich, { s: titles[xi] })), h(Sel, { v: o.x, items: all.map(i => [i, name(i)]), on: v => up({ x: +v }) })), h('div', { class: 'dim' }, T('每一欄是一組：')),
      all.filter(i => i !== o.x).map(i => h('div', { class: 'row', key: i }, h('span', { class: 'grow' }, h(Check, { v: o.on.includes(i), on: v => up({ on: v ? [...o.on, i] : o.on.filter(x => x !== i) }) }, name(i))), ei !== null && o.on.includes(i) && [h('span', { class: 'dim' }, T('誤差')), h(Sel, { v: o.err[i] ?? -1, items: [[-1, T('無')], ...all.filter(j => j !== i && j !== o.x).map(j => [j, name(j)])], on: v => { const e = { ...o.err }; if (+v < 0) delete e[i]; else e[i] = +v; up({ err: e }); } })])))
      : h('div', { class: 'map' }, titles.map((t, c) => h('div', { class: 'row', key: c }, h('span', { class: 'grow' }, h(Rich, { s: t })), h(Sel, { v: o.map[c], items: [[-1, c === gc ? T('目前這組（{0}）', group || T('新的一組')) : '—'], ...all.map(i => [i, name(i)])], on: v => up({ map: o.map.map((x, i) => (i === c ? +v : x)) }) })))),
    h('div', { class: 'row' }, h('span', { class: 'grow' }), h(Btn, { on: () => done(null) }, T('取消')), h(Btn, { main: true, on: commit, disabled: o.wide && !o.on.length }, T('匯入'))));
}
