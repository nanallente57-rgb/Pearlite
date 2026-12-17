// Pearlite 2：所見即所得的標題輸入。
// 畫面上直接顯示上標、下標、斜體、換行；存檔時轉成 matplotlib 的寫法（cm$^{-1}$、$E_{\mathrm{g}}$、換行），
// 引擎畫圖不用改。打字時：x² 上標、x₂ 下標、𝑥 斜體（物理量符號）、⇧↩ 換行、↩ 完成。
import AppKit
import SwiftUI

// ── 文字片段 ↔ matplotlib mathtext ─────────────────────────────────────
struct RichSeg: Equatable {
    var text: String
    var script: Int = 0       // 1 上標、-1 下標
    var italic = false
}

enum RichCodec {
    static let scriptKey = NSAttributedString.Key("pearliteScript")
    static let italicKey = NSAttributedString.Key("pearliteItalic")

    /// mathtext 指令 → 直接看得到的符號
    static let commands: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ",
        "eta": "η", "theta": "θ", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π",
        "rho": "ρ", "sigma": "σ", "tau": "τ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "circ": "°", "degree": "°", "AA": "Å", "pm": "±", "times": "×", "cdot": "·", "infty": "∞",
        "approx": "≈", "leq": "≤", "geq": "≥", "le": "≤", "ge": "≥", "rightarrow": "→", "to": "→", "prime": "′",
        "%": "%", ",": " ", " ": " ", ";": " ", "!": "", "#": "#", "&": "&", "$": "$", "_": "_",
    ]
    static let upright: Set<String> = ["mathrm", "mathregular", "rm", "text", "mathsf"]

    // ── 讀：mathtext → 片段 ──
    static func parse(_ s: String) -> [RichSeg] {
        var out: [RichSeg] = []
        var normal = ""
        func flush() { if !normal.isEmpty { out.append(RichSeg(text: normal)); normal = "" } }
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "$", let close = chars[(i + 1)...].firstIndex(of: "$") {
                let inner = String(chars[(i + 1)..<close])
                if let segs = parseMath(inner) { flush(); out += segs } else { normal += "$" + inner + "$" }
                i = close + 1
            } else if c == "\\", i + 1 < chars.count, chars[i + 1] == "n" {   // 雷達圖舊格式的 \n
                normal += "\n"; i += 2
            } else {
                normal.append(c); i += 1
            }
        }
        flush()
        return merge(out)
    }

    /// 解析 $…$ 裡面；看不懂（例如 \frac）就回 nil，原樣保留
    static func parseMath(_ m: String) -> [RichSeg]? {
        let c = Array(m)
        var i = 0
        var out: [RichSeg] = []

        func readGroup() -> String? {          // 讀 {…}（可巢狀）
            guard i < c.count, c[i] == "{" else { return nil }
            var depth = 0, j = i
            while j < c.count {
                if c[j] == "{" { depth += 1 } else if c[j] == "}" { depth -= 1; if depth == 0 { break } }
                j += 1
            }
            guard j < c.count else { return nil }
            let s = String(c[(i + 1)..<j]); i = j + 1; return s
        }
        func readCommand() -> String {          // 讀 \名稱
            i += 1
            var name = ""
            while i < c.count, c[i].isLetter { name.append(c[i]); i += 1 }
            if name.isEmpty, i < c.count { name = String(c[i]); i += 1 }
            return name
        }
        /// 讀一段內容（不含 ^ _），每個字標上斜體與否
        func content(_ s: String, script: Int) -> [RichSeg]? {
            var segs: [RichSeg] = []
            let cc = Array(s)
            var k = 0
            while k < cc.count {
                let ch = cc[k]
                if ch == "\\" {
                    var name = ""; k += 1
                    while k < cc.count, cc[k].isLetter { name.append(cc[k]); k += 1 }
                    if name.isEmpty, k < cc.count { name = String(cc[k]); k += 1 }
                    if upright.contains(name) {
                        guard k < cc.count, cc[k] == "{", let end = cc[k...].firstIndex(of: "}") else { return nil }
                        segs.append(RichSeg(text: String(cc[(k + 1)..<end]), script: script)); k = end + 1
                    } else if let sym = commands[name] {
                        segs.append(RichSeg(text: sym, script: script))
                    } else { return nil }
                } else if ch == "{" || ch == "}" {
                    k += 1
                } else if ch == "^" || ch == "_" {
                    return nil                  // 巢狀上下標：不處理
                } else {
                    segs.append(RichSeg(text: String(ch), script: script, italic: ch.isLetter)); k += 1
                }
            }
            return segs
        }

        while i < c.count {
            let ch = c[i]
            if ch == "^" || ch == "_" {
                let script = ch == "^" ? 1 : -1
                i += 1
                var body: String
                if let g = readGroup() { body = g }
                else if i < c.count, c[i] == "\\" { body = "\\" + readCommand() }
                else if i < c.count { body = String(c[i]); i += 1 }
                else { return nil }
                guard let segs = content(body, script: script) else { return nil }
                out += segs
            } else {
                // 一般內容一直讀到下一個 ^ 或 _
                var j = i, depth = 0
                while j < c.count {
                    if c[j] == "{" { depth += 1 } else if c[j] == "}" { depth -= 1 }
                    if depth == 0 && (c[j] == "^" || c[j] == "_") && !(j > 0 && c[j - 1] == "\\") { break }
                    j += 1
                }
                guard let segs = content(String(c[i..<j]), script: 0) else { return nil }
                out += segs
                i = j
            }
        }
        return out
    }

    static func merge(_ segs: [RichSeg]) -> [RichSeg] {
        var out: [RichSeg] = []
        for s in segs where !s.text.isEmpty {
            if var last = out.last, last.script == s.script, last.italic == s.italic {
                last.text += s.text; out[out.count - 1] = last
            } else { out.append(s) }
        }
        return out
    }

    // ── 寫：片段 → mathtext ──
    static func encode(_ segs: [RichSeg]) -> String {
        var out = "", inMath = false
        func esc(_ t: String) -> String {
            var r = ""
            for ch in t {
                switch ch {
                case "%", "&", "#", "$", "_", "{", "}": r += "\\" + String(ch)
                case "^": r += "\\^{}"
                case " ": r += "\\ "
                default: r.append(ch)
                }
            }
            return r
        }
        for seg in merge(segs) {
            // 換行一律在數學模式外面
            let lines = seg.text.components(separatedBy: "\n")
            for (n, line) in lines.enumerated() {
                if n > 0 { if inMath { out += "$"; inMath = false }; out += "\n" }
                if line.isEmpty { continue }
                if seg.script == 0 && !seg.italic {
                    if inMath { out += "$"; inMath = false }
                    out += line
                    continue
                }
                if !inMath { out += "$"; inMath = true }
                let hasLetter = line.contains { $0.isLetter }
                let body = (!seg.italic && hasLetter) ? "\\mathrm{\(esc(line))}" : esc(line)
                switch seg.script {
                case 1: out += "^{\(body)}"
                case -1: out += "_{\(body)}"
                default: out += body
                }
            }
        }
        if inMath { out += "$" }
        return out
    }

    // ── 畫面上的樣子 ──
    static func attributes(size: CGFloat, script: Int, italic: Bool) -> [NSAttributedString.Key: Any] {
        var font = NSFont.systemFont(ofSize: script == 0 ? size : size * 0.72)
        if italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        return [.font: font, .foregroundColor: NSColor.labelColor,
                .baselineOffset: script == 1 ? size * 0.36 : script == -1 ? -size * 0.16 : 0,
                scriptKey: script, italicKey: italic]
    }

    static func attributed(_ s: String, size: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for seg in parse(s) {
            out.append(NSAttributedString(string: seg.text, attributes: attributes(size: size, script: seg.script, italic: seg.italic)))
        }
        return out
    }

    static func segments(_ a: NSAttributedString) -> [RichSeg] {
        var segs: [RichSeg] = []
        a.enumerateAttributes(in: NSRange(location: 0, length: a.length)) { attrs, range, _ in
            let t = (a.string as NSString).substring(with: range)
            segs.append(RichSeg(text: t, script: attrs[scriptKey] as? Int ?? 0, italic: attrs[italicKey] as? Bool ?? false))
        }
        return segs
    }

    /// SwiftUI 的 Text 用（表格欄名等只讀的地方）
    static func display(_ s: String, size: CGFloat = 11) -> AttributedString {
        var out = AttributedString()
        for seg in parse(s) {
            var piece = AttributedString(seg.text.replacingOccurrences(of: "\n", with: " "))
            var f = Font.system(size: seg.script == 0 ? size : size * 0.75, weight: .medium)
            if seg.italic { f = f.italic() }
            piece.font = f
            if seg.script != 0 { piece.baselineOffset = seg.script == 1 ? size * 0.35 : -size * 0.15 }
            out += piece
        }
        return out
    }
}


// ── 文字框本體（NSTextView）─────────────────────────────────────────────
final class PearliteTextView: NSTextView {
    /// 目前正在打字的那一個（格式按鈕作用在它身上）
    static weak var current: PearliteTextView?
    var baseSize: CGFloat = 13
    var placeholder = ""
    var onCommit: (() -> Void)?
    var wantsFocus = false          // 一放進視窗就讓游標進來（點圖上的標題後可以直接打字）
    var onFocusChange: ((Bool) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard wantsFocus, let w = window else { return }
        wantsFocus = false
        DispatchQueue.main.async {
            w.makeFirstResponder(self)
            self.setSelectedRange(NSRange(location: self.string.utf16.count, length: 0))
        }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { PearliteTextView.current = self; onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }

    private func attrs(script: Int, italic: Bool) -> [NSAttributedString.Key: Any] {
        RichCodec.attributes(size: baseSize, script: script, italic: italic)
    }

    /// 上標（1）／下標（-1）：有選字就套在選到的字上，沒選就切換接下來打的字
    func toggleScript(_ v: Int) { restyle { s, i in (s == v ? 0 : v, i) } }
    func toggleItalic() { restyle { s, i in (s, !i) } }

    private func restyle(_ f: (Int, Bool) -> (Int, Bool)) {
        let r = selectedRange()
        guard let ts = textStorage else { return }
        if r.length == 0 {
            let s = typingAttributes[RichCodec.scriptKey] as? Int ?? 0
            let i = typingAttributes[RichCodec.italicKey] as? Bool ?? false
            let (ns, ni) = f(s, i)
            typingAttributes = attrs(script: ns, italic: ni)
            return
        }
        // 以選取範圍的第一個字決定是開還是關，整段一起改
        let first = ts.attributes(at: r.location, effectiveRange: nil)
        let (ns, ni) = f(first[RichCodec.scriptKey] as? Int ?? 0, first[RichCodec.italicKey] as? Bool ?? false)
        let changeScript = ns != (first[RichCodec.scriptKey] as? Int ?? 0)
        guard shouldChangeText(in: r, replacementString: nil) else { return }
        ts.beginEditing()
        ts.enumerateAttributes(in: r) { a, sub, _ in
            let s = changeScript ? ns : (a[RichCodec.scriptKey] as? Int ?? 0)
            let i = changeScript ? (a[RichCodec.italicKey] as? Bool ?? false) : ni
            ts.setAttributes(attrs(script: s, italic: i), range: sub)
        }
        ts.endEditing()
        didChangeText()
        typingAttributes = attrs(script: ns, italic: ni)
    }

    func insertSymbol(_ s: String) {
        insertText(NSAttributedString(string: s, attributes: typingAttributes), replacementRange: selectedRange())
    }

    func insertLineBreak() { insertNewlineIgnoringFieldEditor(nil) }

    // ↩ 完成；⇧↩ 或 ⌥↩ 換行
    override func insertNewline(_ sender: Any?) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) || flags.contains(.option) { insertNewlineIgnoringFieldEditor(sender) }
        else if let c = onCommit { c() } else { window?.makeFirstResponder(nil) }
    }
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(nil) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(nil) }
    override func cancelOperation(_ sender: Any?) { if let c = onCommit { c() } else { window?.makeFirstResponder(nil) } }

    // ⌃⌘= 上標、⌃⌘- 下標、⌘I 斜體（和 Pages、Word 一樣）
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let k = event.charactersIgnoringModifiers ?? ""
        if f == [.control, .command] && (k == "=" || k == "+") { toggleScript(1); return true }
        if f == [.control, .command] && k == "-" { toggleScript(-1); return true }
        if f == [.command] && k.lowercased() == "i" { toggleItalic(); return true }
        return super.performKeyEquivalent(with: event)
    }

    // 貼上：只要文字；如果是 cm$^{-1}$ 這種寫法就直接變成上標
    override func paste(_ sender: Any?) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let a = NSMutableAttributedString()
        for seg in RichCodec.parse(s) {
            a.append(NSAttributedString(string: seg.text, attributes: attrs(script: seg.script, italic: seg.italic)))
        }
        insertText(a, replacementRange: selectedRange())
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, !placeholder.isEmpty {
            let p = NSAttributedString(string: placeholder, attributes: [.font: NSFont.systemFont(ofSize: baseSize),
                                                                          .foregroundColor: NSColor.placeholderTextColor])
            p.draw(at: NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0), y: textContainerInset.height))
        }
    }
}

// ── SwiftUI 用的包裝 ────────────────────────────────────────────────
struct RichField: NSViewRepresentable {
    @Binding var text: String               // matplotlib 寫法
    var placeholder = ""
    var fontSize: CGFloat = 13
    var autoFocus = false
    var commit: (() -> Void)? = nil
    var onFocus: ((Bool) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PearliteTextView {
        let tv = PearliteTextView(usingTextLayoutManager: false)
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        tv.textContainerInset = NSSize(width: 0, height: 2)
        tv.textContainer?.lineFragmentPadding = 2
        tv.textContainer?.widthTracksTextView = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.baseSize = fontSize
        tv.placeholder = placeholder
        tv.onCommit = commit
        tv.typingAttributes = RichCodec.attributes(size: fontSize, script: 0, italic: false)
        tv.textStorage?.setAttributedString(RichCodec.attributed(text, size: fontSize))
        tv.delegate = context.coordinator
        tv.wantsFocus = autoFocus
        tv.onFocusChange = onFocus
        return tv
    }

    func updateNSView(_ tv: PearliteTextView, context: Context) {
        context.coordinator.parent = self
        let dark = context.environment.colorScheme == .dark        // 字色跟著面板深淺（Zeiss 的深色設定面板）
        if (tv.appearance?.name == .darkAqua) != dark { tv.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        tv.onCommit = commit
        tv.onFocusChange = onFocus
        // 外面改了（例如換範本、在別處改了同一個標題）才重設內容，打字中不動游標
        if RichCodec.encode(RichCodec.segments(tv.attributedString())) != text {
            let sel = tv.selectedRange()
            tv.textStorage?.setAttributedString(RichCodec.attributed(text, size: fontSize))
            tv.setSelectedRange(NSRange(location: min(sel.location, tv.string.utf16.count), length: 0))
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: PearliteTextView, context: Context) -> CGSize? {
        let w = max(proposal.width ?? 200, 30)
        guard let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        tc.containerSize = NSSize(width: w, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let h = max(lm.usedRect(for: tc).height, fontSize * 1.25) + tv.textContainerInset.height * 2
        return CGSize(width: w, height: ceil(h))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichField
        init(_ p: RichField) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? PearliteTextView else { return }
            let s = RichCodec.encode(RichCodec.segments(tv.attributedString()))
            if s != parent.text { parent.text = s }
            tv.invalidateIntrinsicContentSize()
        }
    }
}

/// 一般文字框（設定面板、表格用）：點進去打字時，正下方出現上標／下標／斜體等按鈕
struct RichBox: View {
    @Binding var text: String
    var placeholder = ""
    var cell = false            // 表格裡的格子：和旁邊的數字格同樣的灰底、高度、字級
    var formats: String? = nil  // 格式列只放哪些（"sub"＝只有下標）
    /// 標題框樣式（Pearlite › Title Boxes）：white＝白底細框（預設，他比較喜歡）；gray＝和其他輸入框一樣的灰底
    @AppStorage("titleBoxStyle") private var boxStyle = "white"
    @State private var editing = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if cell {
                // 表格格子：格式按鈕一律小小的放在格子裡面右邊，不另外多一列（多一列會把這一列撐高，旁邊的格子就錯位）。
                // 沒指定格式的格子（雷達的維度、單位）給上標、下標就夠了：格子只有一行，不用換行和符號
                HStack(spacing: 1) {
                    RichField(text: $text, placeholder: placeholder, fontSize: 12, onFocus: focusChanged)
                    if editing {
                        FormatBar(only: formats ?? "sup,sub", compact: true)
                            .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
                    }
                }
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    // 平常灰底，打字時變白底（和晶面格一樣）
                    .background(RoundedRectangle(cornerRadius: Theme.radiusSmall)
                        .fill(editing ? AnyShapeStyle(Color(nsColor: .textBackgroundColor)) : AnyShapeStyle(.quinary)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall)
                        .strokeBorder(editing ? Theme.focusLine : .clear, lineWidth: Theme.selectLine))
            } else if boxStyle == "white" {
                RichField(text: $text, placeholder: placeholder, onFocus: focusChanged)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall)
                        .strokeBorder(editing ? Theme.focusLine : Color.primary.opacity(0.15), lineWidth: editing ? Theme.selectLine : 0.5))
                    .alignmentGuide(.firstTextBaseline) { d in d[.top] + Self.baseline(pad: 2) }
            } else {
                RichField(text: $text, placeholder: placeholder, onFocus: focusChanged)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: Theme.radiusSmall)       // 灰底：打字時變白底
                        .fill(editing ? AnyShapeStyle(Color(nsColor: .textBackgroundColor)) : AnyShapeStyle(.quinary)))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall)
                        .strokeBorder(editing ? Theme.focusLine : .clear, lineWidth: Theme.selectLine))
                    .alignmentGuide(.firstTextBaseline) { d in d[.top] + Self.baseline(pad: 1) }
            }
            if editing && !cell {
                // 放得下就和提示排一行，太窄就提示放下一行
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { bar; Text(FormatBar.hint(formats)).font(.caption2).foregroundStyle(.secondary).fixedSize() }
                    VStack(alignment: .leading, spacing: 2) { bar; Text(FormatBar.hint(formats)).font(.caption2).foregroundStyle(.secondary) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy(duration: 0.18), value: editing)
    }

    /// 框裡第一行字的基線（文字框沒有基線資訊，表單會把左邊的標題對歪）：內距＋文字框上緣＋字的上伸部
    static func baseline(pad: CGFloat) -> CGFloat { pad + 2 + NSFont.systemFont(ofSize: 13).ascender }

    private var bar: some View {
        FormatBar(only: formats)
            .controlSize(.small)
            .padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            .fixedSize()
    }

    private func focusChanged(_ on: Bool) {
        hideTask?.cancel()
        if on { editing = true; return }
        // 點格式按鈕的那一下可能讓文字框短暫失去焦點：稍等再收起
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { editing = false }
        }
    }
}

// ── 格式按鈕：上標、下標、斜體、換行、常用符號 ──────────────────────────────
struct FormatBar: View {
    static let hint = T("選取文字後按 x² 或 x₂ 設上下標，⇧↩ 換行")
    static let common = ["°", "μ", "Å", "±", "×", "·", "−", "≈", "≤", "≥", "→", "∞", "′"]
    static let greek = ["α", "β", "γ", "δ", "ε", "θ", "λ", "μ", "π", "ρ", "σ", "τ", "φ", "ω", "Δ", "Ω"]
    /// 只留哪些格式（例如相的名稱只要下標）：nil＝全部
    var only: String? = nil
    /// 放在表格格子裡面：按鈕小一號
    var compact = false

    static func hint(_ only: String?) -> String {
        guard let only else { return hint }
        return only.contains("italic") ? T("選取文字後按 x₂ 設下標、按 𝐼 設斜體") : T("選取文字後按 x₂ 設下標")
    }

    private func allows(_ k: String) -> Bool { only.map { $0.split(separator: ",").contains(Substring(k)) } ?? true }

    var body: some View {
        HStack(spacing: 2) {
            if allows("sup") { button("textformat.superscript", T("上標 ⌃⌘=")) { $0.toggleScript(1) } }
            if allows("sub") { button("textformat.subscript", T("下標 ⌃⌘-")) { $0.toggleScript(-1) } }
            if allows("italic") { button("italic", T("斜體 ⌘I")) { $0.toggleItalic() } }
            if only == nil { button("return", T("換行 ⇧↩")) { $0.insertLineBreak() } }
            if only == nil { symbolMenu }
        }
    }

    private var symbolMenu: some View {
            Menu {
                Section(T("常用")) { ForEach(Self.common, id: \.self) { s in Button(s) { act { $0.insertSymbol(s) } } } }
                Section(T("希臘字母")) { ForEach(Self.greek, id: \.self) { s in Button(s) { act { $0.insertSymbol(s) } } } }
            } label: {
                Text("Ω").font(.system(size: 13, weight: .medium)).frame(width: 26, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(T("符號"))
    }

    private func act(_ f: (PearliteTextView) -> Void) {
        guard let tv = PearliteTextView.current else { return }
        tv.window?.makeFirstResponder(tv)
        f(tv)
    }

    private func button(_ icon: String, _ help: String, _ f: @escaping (PearliteTextView) -> Void) -> some View {
        Button { act(f) } label: {
            Image(systemName: icon).font(compact ? .system(size: 10, weight: .medium) : nil)
                .frame(width: compact ? 16 : 26, height: compact ? 16 : 22)
        }
            .buttonStyle(.borderless).help(help)
    }
}
