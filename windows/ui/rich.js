// 所見即所得的標題輸入：畫面上直接是上標、下標、斜體、換行；存檔時轉成 matplotlib 的寫法（cm$^{-1}$、$E_{\mathrm{g}}$）。
// 對照 Mac 版的 RichText.swift
import { cx, h, Icon, openMenu, T, useEffect, useRef, useState, cmdKey } from './lib.js';
import { setting } from './core.js';

const CMD = { alpha: 'α', beta: 'β', gamma: 'γ', delta: 'δ', epsilon: 'ε', varepsilon: 'ε', zeta: 'ζ', eta: 'η', theta: 'θ', kappa: 'κ', lambda: 'λ', mu: 'μ', nu: 'ν', xi: 'ξ', pi: 'π',
  rho: 'ρ', sigma: 'σ', tau: 'τ', phi: 'φ', varphi: 'φ', chi: 'χ', psi: 'ψ', omega: 'ω', Gamma: 'Γ', Delta: 'Δ', Theta: 'Θ', Lambda: 'Λ', Sigma: 'Σ', Phi: 'Φ', Psi: 'Ψ', Omega: 'Ω',
  circ: '°', degree: '°', AA: 'Å', pm: '±', times: '×', cdot: '·', infty: '∞', approx: '≈', leq: '≤', geq: '≥', le: '≤', ge: '≥', rightarrow: '→', to: '→', prime: '′',
  '%': '%', ',': ' ', ' ': ' ', ';': ' ', '!': '', '#': '#', '&': '&', $: '$', _: '_', '{': '{', '}': '}' };
const UP = ['mathrm', 'mathregular', 'rm', 'text', 'mathsf'], isL = c => /\p{L}/u.test(c);

/** 讀：mathtext → 片段 {t 文字, s 1 上標／-1 下標, i 斜體} */
export function parse(str) {
  const out = [], c = [...String(str || '')];
  let normal = '', i = 0;
  const flush = () => { if (normal) out.push({ t: normal, s: 0, i: false }); normal = ''; };
  while (i < c.length) {
    const close = c[i] === '$' ? c.indexOf('$', i + 1) : -1;
    if (close > 0) {
      const inner = c.slice(i + 1, close), m = math(inner);
      if (m) { flush(); out.push(...m); } else normal += '$' + inner.join('') + '$';
      i = close + 1;
    } else if (c[i] === '\\' && c[i + 1] === 'n') { normal += '\n'; i += 2; } else normal += c[i++];
  }
  flush();
  return merge(out);
}
function math(c) {
  const out = [];
  let i = 0;
  const cmd = (a, k) => { let n = ''; while (k < a.length && isL(a[k])) n += a[k++]; if (!n && k < a.length) n = a[k++]; return [n, k]; };
  const content = (a, s) => {
    const segs = [];
    for (let k = 0; k < a.length;) {
      if (a[k] === '\\') {
        const [n, j] = cmd(a, k + 1);
        k = j;
        if (UP.includes(n)) {
          let e = -1;
          for (let q = k, d = 0; a[k] === '{' && q < a.length; q++) { if (a[q] === '\\') q++; else if (a[q] === '{') d++; else if (a[q] === '}' && --d === 0) { e = q; break; } }
          if (e < 0) return null;
          segs.push({ t: a.slice(k + 1, e).join('').replace(/\\(.)/g, '$1'), s, i: false });
          k = e + 1;
        } else if (n in CMD) segs.push({ t: CMD[n], s, i: false }); else return null;
      } else if (a[k] === '{' || a[k] === '}') k++;
      else if (a[k] === '^' || a[k] === '_') return null;
      else { segs.push({ t: a[k], s, i: isL(a[k]) }); k++; }
    }
    return segs;
  };
  while (i < c.length) {
    let body, s = 0;
    if (c[i] === '^' || c[i] === '_') {
      s = c[i] === '^' ? 1 : -1; i++;
      if (c[i] === '{') {
        let d = 0, j = i;
        for (; j < c.length; j++) { if (c[j] === '\\') j++; else if (c[j] === '{') d++; else if (c[j] === '}' && --d === 0) break; }
        if (j >= c.length) return null;
        body = c.slice(i + 1, j); i = j + 1;
      } else if (c[i] === '\\') { const j = cmd(c, i + 1)[1]; body = c.slice(i, j); i = j; } else if (i < c.length) body = [c[i++]]; else return null;
    } else {
      let j = i, d = 0;
      while (j < c.length) {
        if (c[j] === '\\') { j += 2; continue; }
        if (c[j] === '{') d++; else if (c[j] === '}') d--;
        if (d === 0 && (c[j] === '^' || c[j] === '_')) break;
        j++;
      }
      body = c.slice(i, j); i = j;
    }
    const segs = content(body, s);
    if (!segs) return null;
    out.push(...segs);
  }
  return out;
}
export function merge(segs) {
  const out = [];
  for (const x of segs) {
    const l = out[out.length - 1];
    if (!x.t) continue;
    if (l && l.s === x.s && l.i === x.i) l.t += x.t; else out.push({ ...x });
  }
  return out;
}
/** 寫：片段 → mathtext（換行一律在數學模式外面） */
export function encode(segs) {
  const esc = t => t.replace(/[%&#$_{}^ ]/g, m => (m === '^' ? '\\^{}' : '\\' + m));
  let out = '', on = false;
  for (const x of merge(segs)) x.t.split('\n').forEach((line, n) => {
    if (n) { if (on) out += '$'; on = false; out += '\n'; }
    if (!line) return;
    if (!x.s && !x.i) { if (on) out += '$'; on = false; out += line; return; }
    if (!on) { out += '$'; on = true; }
    const b = !x.i && /\p{L}/u.test(line) ? `\\mathrm{${esc(line)}}` : esc(line);
    out += x.s === 1 ? `^{${b}}` : x.s === -1 ? `_{${b}}` : b;
  });
  return out + (on ? '$' : '');
}
export const plain = s => parse(s).map(x => x.t).join('').replace(/\n/g, ' ');
const cls = x => cx(x.s === 1 && 'sup', x.s === -1 && 'sub', x.i && 'it');
/** 只看不改的地方（欄名、標籤） */
export const Rich = ({ s }) => h('span', { class: 'rich' }, parse(s).map(x => h('span', { class: cls(x) }, x.t.replace(/\n/g, ' '))));

// ── 文字框本體 ──
let active = null;                 // 正在打字的那一個（格式按鈕作用在它身上）
class Editor {
  constructor(el) { this.el = el; this.segs = []; this.undo = []; this.pending = null; }
  draw(sel) {
    const last = this.segs[this.segs.length - 1];
    this.el.replaceChildren(...this.segs.map(x => { const e = document.createElement('span'); e.className = cls(x); e.dataset.s = x.s; if (x.i) e.dataset.i = 1; e.textContent = x.t; return e; }));
    if (last && last.t.endsWith('\n')) { const b = document.createElement('br'); b.dataset.x = 1; this.el.append(b); }
    this.el.classList.toggle('empty', !this.segs.length);
    if (sel) this.select(...sel);
  }
  read() {
    const out = [];
    const walk = (n, s, i) => {
      if (n.nodeType === 3) return out.push({ t: n.data, s, i });
      if (n.nodeName === 'BR') return n.dataset.x || (n === this.el.lastChild && out.length === 0) ? 0 : out.push({ t: '\n', s, i });
      if (n.dataset && n.dataset.s !== undefined) { s = +n.dataset.s; i = !!n.dataset.i; }
      n.childNodes.forEach(k => walk(k, s, i));
    };
    this.el.childNodes.forEach(n => walk(n, 0, false));
    return merge(out);
  }
  get len() { return this.segs.reduce((a, x) => a + x.t.length, 0); }
  sel() {
    const g = getSelection();
    if (!g.rangeCount || !this.el.contains(g.anchorNode)) return [this.len, this.len];
    const at = (n, o) => { const r = document.createRange(); r.setStart(this.el, 0); r.setEnd(n, o); return r.toString().length; };
    const a = at(g.anchorNode, g.anchorOffset), b = at(g.focusNode, g.focusOffset);
    return [Math.min(a, b), Math.max(a, b)];
  }
  select(a, b = a) {
    const find = o => {
      for (const e of this.el.childNodes) { const t = e.firstChild; if (!t) continue; if (o <= t.data.length) return [t, o]; o -= t.data.length; }
      return [this.el, this.el.childNodes.length];
    };
    getSelection().setBaseAndExtent(...find(a), ...find(b));
  }
  cut(a, b) {                       // 分成前、中、後三段
    const p = [[], [], []];
    let o = 0;
    for (const x of this.segs) {
      for (const [k, lo, hi] of [[0, 0, a], [1, a, b], [2, b, Infinity]]) { const t = x.t.slice(Math.max(0, lo - o), Math.max(0, hi - o)); if (t) p[k].push({ ...x, t }); }
      o += x.t.length;
    }
    return p;
  }
  styleAt(o) { if (this.pending) return this.pending; const x = this.cut(0, Math.max(o, 1))[1].pop(); return x && o > 0 ? { s: x.s, i: x.i } : { s: 0, i: false }; }
  change(segs, sel) { this.undo.push([this.segs, this.sel()]); if (this.undo.length > 100) this.undo.shift(); this.segs = merge(segs); this.draw(sel); this.on(encode(this.segs)); }
  insert(list) {
    const [a, b] = this.sel(), st = this.styleAt(a), [p, , q] = this.cut(a, b);
    if (typeof list === 'string') list = [{ t: list, ...st }];
    const n = list.reduce((k, x) => k + x.t.length, 0);
    this.change([...p, ...list, ...q], [a + n]);
  }
  restyle(f) {
    const [a, b] = this.sel();
    if (a === b) { this.pending = f(this.styleAt(a)); this.bar && this.bar(); return; }
    const [p, m, q] = this.cut(a, b), was = m[0], now = f(was), script = now.s !== was.s;
    this.change([...p, ...m.map(x => (script ? { ...x, s: now.s } : { ...x, i: now.i })), ...q], [a, b]);
  }
  script(v) { this.restyle(x => ({ s: x.s === v ? 0 : v, i: x.i })); }
  italic() { this.restyle(x => ({ s: x.s, i: !x.i })); }
  back() { const u = this.undo.pop(); if (u) { this.segs = u[0]; this.draw(u[1]); this.on(encode(this.segs)); } }
  native() { const segs = this.read(), s = this.sel(); this.undo.push([this.segs, s]); this.segs = segs; this.draw(s); this.on(encode(segs)); }
}
export function RichField({ v, on, prompt, size = 13, autofocus, commit, onfocus, c }) {
  const el = useRef(null), ed = useRef(null), comp = useRef(null);
  useEffect(() => {
    ed.current = new Editor(el.current);
    if (autofocus) queueMicrotask(() => { el.current && el.current.focus(); ed.current.select(ed.current.len); });
    return () => { if (active === ed.current) active = null; };
  }, []);
  useEffect(() => {
    const e = ed.current;
    e.on = on;
    if (!comp.current && encode(e.segs) !== (v || '')) { e.segs = parse(v); e.draw(document.activeElement === el.current ? [Math.min(e.sel()[0], e.len)] : null); }
  });
  const done = () => (commit ? commit() : el.current.blur());
  return h('div', {
    ref: el, html: '', class: cx('richfield empty', c), contenteditable: 'true', spellcheck: 'false', role: 'textbox', 'data-ph': prompt || '', style: { fontSize: size + 'px' },
    onfocus: () => { active = ed.current; ed.current.pending = null; onfocus && onfocus(true); },
    onblur: () => onfocus && onfocus(false),
    onkeydown: e => {
      const d = ed.current;
      if (e.isComposing) return;
      e.stopPropagation();
      if (e.key === 'Enter') { e.preventDefault(); if (e.shiftKey || e.altKey) d.insert('\n'); else done(); } else if (e.key === 'Escape') { e.preventDefault(); done(); } else if (cmdKey(e) && !e.altKey) {
        const k = e.key.toLowerCase();
        if (k === '=' || k === '+') { e.preventDefault(); d.script(e.shiftKey ? 1 : -1); } else if (k === 'i') { e.preventDefault(); d.italic(); } else if (k === 'z') { e.preventDefault(); d.back(); } else if (k === 'b' || k === 'u') e.preventDefault();
        else if (k === 's' || k === 'e') { e.preventDefault(); done(); window.dispatchEvent(new KeyboardEvent('keydown', { key: k, ctrlKey: e.ctrlKey, metaKey: e.metaKey, code: e.code })); }
      } else if (/^Arrow|Home|End/.test(e.key)) d.pending = null;
    },
    onbeforeinput: e => {
      const d = ed.current;
      if (comp.current || e.isComposing) return;
      if (e.inputType === 'insertText' && e.data != null) { e.preventDefault(); d.insert(e.data); } else if (/insertParagraph|insertLineBreak/.test(e.inputType)) { e.preventDefault(); d.insert('\n'); } else if (/^format|^history/.test(e.inputType)) { e.preventDefault(); if (e.inputType === 'historyUndo') d.back(); }
    },
    oncompositionstart: () => (comp.current = [ed.current.sel()[0], ed.current.styleAt(ed.current.sel()[0])]),
    oncompositionend: e => {
      const d = ed.current, [a, st] = comp.current || [0, null];
      setTimeout(() => {
        comp.current = null;
        d.native();
        if (st && e.data) { const [p, m, q] = d.cut(a, a + e.data.length); d.segs = merge([...p, ...m.map(x => ({ ...x, ...st })), ...q]); d.draw([a + e.data.length]); d.on(encode(d.segs)); }
      });
    },
    oninput: () => { if (!comp.current) ed.current.native(); },
    onpaste: e => { e.preventDefault(); ed.current.insert(parse(e.clipboardData.getData('text/plain').replace(/\r\n?/g, '\n').replace(/\n$/, ''))); },
    ondrop: e => e.preventDefault(),
  });
}

// ── 格式按鈕：上標、下標、斜體、換行、常用符號 ──
const COMMON = ['°', 'μ', 'Å', '±', '×', '·', '−', '≈', '≤', '≥', '→', '∞', '′'], GREEK = ['α', 'β', 'γ', 'δ', 'ε', 'θ', 'λ', 'μ', 'π', 'ρ', 'σ', 'τ', 'φ', 'ω', 'Δ', 'Ω'];
export function FormatBar({ only, compact }) {
  const ok = k => !only || only.split(',').includes(k);
  const b = (k, tip, t, f) => h('button', { type: 'button', key: k, tabindex: -1, title: tip, onpointerdown: e => { e.preventDefault(); e.stopPropagation(); active && f(active); } }, t);
  const sym = s => ({ t: s, on: () => { if (active) { active.el.focus(); active.insert(s); } } });
  return h('span', { class: cx('fmt', compact && 'compact') },
    ok('sup') && b('sup', T('上標 Ctrl+Shift+='), ['x', h('sup', null, '2')], a => a.script(1)),
    ok('sub') && b('sub', T('下標 Ctrl+='), ['x', h('sub', null, '2')], a => a.script(-1)),
    ok('italic') && b('it', T('斜體 Ctrl+I'), h('i', null, 'I'), a => a.italic()),
    !only && b('br', T('換行 Shift+Enter'), h(Icon, { n: 'enter', s: 14 }), a => a.insert('\n')),
    !only && h('button', { type: 'button', key: 'sym', tabindex: -1, title: T('符號'), onpointerdown: e => {
      e.preventDefault(); e.stopPropagation();
      const r = e.currentTarget.getBoundingClientRect();
      openMenu(r.left, r.bottom + 3, [{ head: T('常用') }, { grid: COMMON.map(sym) }, { head: T('希臘字母') }, { grid: GREEK.map(sym) }]);
    } }, 'Ω'));
}
const hint = only => !only ? T('選取文字後按 x² 或 x₂ 設上下標，Shift+Enter 換行') : only.includes('italic') ? T('選取文字後按 x₂ 設下標、按 𝐼 設斜體') : T('選取文字後按 x₂ 設下標');
/** 一般文字框：點進去打字時，正下方（表格裡＝格子裡面）出現格式按鈕 */
export function RichBox({ v, on, prompt, cell, formats, cellProps }) {
  const [edit, setEdit] = useState(false), t = useRef(0);
  const focus = f => { clearTimeout(t.current); if (f) setEdit(true); else t.current = setTimeout(() => setEdit(false), 250); };
  const field = h(RichField, { v, on, prompt, size: cell ? 12 : 13, onfocus: focus });
  return h('div', { class: cx('richbox', cell && 'cell', edit && 'edit', !cell && setting('titleBoxStyle', 'white') === 'gray' && 'gray'), ...cellProps },
    h('div', { class: 'rb' }, field, cell && edit && h(FormatBar, { only: formats || 'sup,sub', compact: true })),
    !cell && edit && h('div', { class: 'rh' }, h(FormatBar, { only: formats }), h('small', null, hint(formats))));
}
