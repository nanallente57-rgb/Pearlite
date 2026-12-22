// 設定視窗：一般、外觀、識圖（對照 Mac 版的 Settings.swift）
import { api, Btn, emit, Field, h, host, IBtn, L, menuAt, Seg, Sel, Spin, T, useEffect, useState } from './lib.js';
import { S, saveSetting, setting } from './core.js';
import { Row, Section } from './inspector.js';

export const openSettings = t => { S.settingsTab = t || S.settingsTab || 'general'; S.settingsOpen = true; emit(); };
export function SettingsDialog() {
  const close = () => { S.settingsOpen = false; emit(); }, t = S.settingsTab;
  return h('div', { class: 'veil', onpointerdown: e => { if (e.target === e.currentTarget) close(); }, onkeydown: e => { if (e.key === 'Escape') { e.stopPropagation(); close(); } } }, h('div', { class: 'dialog', role: 'dialog', 'aria-label': T('設定'), tabindex: -1, autofocus: true },
    h('div', { class: 'row' }, h('span', { class: 'grow' }), h(Seg, { v: t, items: [['general', T('一般')], ['look', T('外觀')], ['ocr', T('識圖')]], on: openSettings }), h('span', { class: 'grow' }), h(IBtn, { icon: 'x', on: close, tip: T('關閉') })), t === 'general' ? h(General) : t === 'look' ? h(Look) : h(OCR)));
}
function General() {
  const [size, setSize] = useState(''), lang = setting('language', 'system');
  useEffect(() => { api('cache_size').then(r => setSize(r.text), () => {}); }, []);
  return h('div', null, h(Section, { t: T('語言') }, h(Row, { t: T('語言') }, h(Sel, { v: lang, items: [['system', T('跟隨系統')], ['zh-Hant', '繁體中文'], ['zh-Hans', '简体中文'], ['en', 'English']], on: v => { if (S.startLang === undefined) S.startLang = lang; saveSetting('language', v === 'system' ? null : v); } })),
    S.startLang !== undefined && S.startLang !== lang && h(Row, { t: T('重新開啟 Pearlite 後套用') }, h(Btn, { small: true, on: () => host('relaunch') }, T('立即重新開啟')))),
  h(Section, { t: T('檔案'), foot: T('圖庫、專案、匯入的照片和匯出的圖都放在資料夾（{0}），可以自己整理。快取是預覽和縮圖，清除後會在需要時重畫。', S.root) }, h(Row, { t: T('資料夾') }, h(Btn, { small: true, on: () => api('open_folder', { which: 'data' }) }, T('在檔案總管中打開'))),
    h(Row, { t: T('快取') }, h('span', { class: 'dim mono' }, size), h(Btn, { small: true, on: () => api('cache_clear').then(r => setSize(r.text)) }, T('清除')))), h('small', { class: 'foot' }, 'Pearlite ' + S.version));
}
function Look() {
  return h('div', null, h(Section, { t: T('介面風格'), foot: T('只改變 App 的外觀，圖和匯出的檔案不受影響。') }, h(Seg, { full: true, v: setting('theme', 'native'), items: [['native', T('原生')], ['zeiss', 'Zeiss'], ['claude', 'Claude']], on: v => saveSetting('theme', v) })),
    L.lang !== 'en' && h(Section, { t: T('側邊欄') }, h(Row, { t: T('「新圖」') }, h(Seg, { v: setting('newFigureColumns', 2), items: [[1, T('一欄')], [2, T('兩欄')]], on: v => saveSetting('newFigureColumns', v) }))),
    h(Section, { t: T('設定面板') }, h(Row, { t: T('標題輸入框') }, h(Seg, { v: setting('titleBoxStyle', 'white'), items: [['white', T('白底')], ['gray', T('灰底')]], on: v => saveSetting('titleBoxStyle', v) })), h(Row, { t: T('拼版選圖預設顯示') }, h(Seg, { v: setting('figurePickerMode', 'grid'), items: [['grid', T('縮圖')], ['list', T('名稱')]], on: v => saveSetting('figurePickerMode', v) }))));
}
function OCR() {
  const src = setting('ocrSource', 'builtin'), svc = setting('ocrService', 'claude'), mk = 'ocrModel.' + svc, model = setting(mk, svc === 'claude' ? 'claude-opus-5-5' : ''), [has, setHas] = useState(false), [key, setKey] = useState(null), [list, setList] = useState([]), [status, setStatus] = useState(''), [busy, setBusy] = useState(false);
  useEffect(() => { setKey(null); setList([]); setStatus(''); api('ocr_has_key', { service: svc }).then(r => setHas(r.has), () => {}); }, [svc]);
  const store = async () => { if (key === null) return; await api('ocr_key', { service: svc, key }); setHas(!!key.trim()); setKey(null); };
  const run = async f => { setBusy(true); setStatus(''); try { await store(); setStatus(await f()); } catch (e) { setStatus(e.message); } finally { setBusy(false); } };
  const models = async () => { const r = await api('ocr_models', { service: svc }); setList(r.models); return r.models.length ? T('找到 {0} 個模型', r.models.length) : T('沒有可用的模型'); };
  return h('div', null, h(Section, { t: T('辨識方式'), foot: src === 'api' ? T('截圖會傳送到你選擇的服務，費用和隱私依該服務的規定。') : T('使用 Windows 的文字辨識，全部在這台電腦上處理。能辨識哪些語言，取決於 Windows 安裝了哪些語言。') }, h(Seg, { full: true, v: src === 'api' ? 'api' : 'builtin', items: [['builtin', T('內建')], ['api', T('自己的模型')]], on: v => saveSetting('ocrSource', v) })),
    src === 'api' && h(Section, { t: T('自己的模型'), foot: T('金鑰加密存在這台電腦，只有你的 Windows 帳號能讀取。') }, h(Row, { t: T('服務') }, h(Sel, { v: svc, items: [['claude', 'Claude'], ['openai', 'OpenAI'], ['gemini', 'Gemini'], ['other', T('其他（OpenAI 格式）')]], on: v => saveSetting('ocrService', v) })),
      svc === 'other' && h(Row, { t: T('網址') }, h(Field, { v: setting('ocrURL', ''), on: v => saveSetting('ocrURL', v), prompt: 'http://localhost:11434/v1', w: 240 })),
      h(Row, { t: T('API 金鑰') }, h('input', { class: 'field', type: 'password', autocomplete: 'off', style: { width: '240px' }, value: key ?? '', placeholder: has ? '••••••••' : svc === 'other' ? T('不需要時留空') : '', oninput: e => setKey(e.target.value), onblur: store, onkeydown: e => { if (e.key === 'Enter') store(); } })),
      h(Row, { t: T('模型') }, h(Field, { v: model, on: v => saveSetting(mk, v.trim()), w: 208 }), h(IBtn, { icon: 'down', s: 12, on: e => menuAt(e, [...list.map(m => ({ t: m, on: () => saveSetting(mk, m) })), list.length && null, { t: T('讀取可用的模型'), on: () => run(models) }].filter(x => x !== 0), 'right') })),
      h(Row, { t: h('span', { class: 'row dim' }, busy && h(Spin, { s: 13 }), status || T('測試會傳送一張小表格')) }, h(Btn, { small: true, disabled: busy, on: () => run(async () => ((await api('ocr_test')).good ? T('可以使用') : T('有回應，但讀出來的內容不對，換一個模型試試'))) }, T('測試')))));
}
