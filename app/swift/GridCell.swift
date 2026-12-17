// Pearlite 2：表格的格子（像 Excel）。
// ・方向鍵、Return、Tab 在同一張表的數據格之間移動（不會跑到別張表，也不會跳到灰色的名稱格）
// ・晶面格：平常是灰底、自動加括號；點進去變白底，只要打數字（111、1-10）
// ・點到面板其他地方就結束輸入（EditingResigner）
import AppKit
import SwiftUI

/// 一張表的移動範圍：記住每一格的輸入框，方向鍵照這個順序移動
final class GridNav {
    struct ID: Hashable { let row: Int; let col: Int }      // row -1＝可以改的表頭（曲面的 X 值、線掃的元素）
    private final class Weak { weak var field: NSTextField?; init(_ f: NSTextField) { field = f } }
    private var fields: [ID: Weak] = [:]
    var rows: [Int] = []            // 由上到下（目前這一頁顯示的列）
    var cols: [Int] = []            // 由左到右（只有白色的數據格）
    var grow: (() -> Int?)?         // 最後一列按 Return：新增一列，回傳新列的位置
    private var pending: ID?

    func register(_ f: NSTextField, _ id: ID) {
        if fields[id]?.field !== f { fields[id] = Weak(f) }
        if pending == id { pending = nil; DispatchQueue.main.async { self.focus(id) } }
    }
    func unregister(_ f: NSTextField, _ id: ID) { if fields[id]?.field === f { fields[id] = nil } }

    /// 游標移到這一格，整格選起來（直接打字就取代，和 Excel 一樣）
    func focus(_ id: ID) {
        guard let f = fields[id]?.field, let w = f.window else { return }
        w.makeFirstResponder(f)
        f.currentEditor()?.selectAll(nil)
        Self.reveal(f)
    }

    /// 捲到看得到這一格：先捲表格自己（左右），再捲設定面板（上下）；每一層捲最少的距離，四周多留一點邊
    static func reveal(_ f: NSView) {
        let r = f.bounds.insetBy(dx: -16, dy: -10)          // 外框比輸入框大（左右內距 6pt）：多留一些
        var a: NSView? = f
        while let x = a {
            if x.superview is NSClipView { x.scrollToVisible(f.convert(r, to: x)) }
            a = x.superview
        }
    }

    enum Step { case up, down, left, right, next, prev, enter, enterUp }

    /// 移一格；到邊了就停在原地。回傳 true＝這個按鍵已經處理（不要再交給輸入框）
    @discardableResult func move(_ id: ID, _ s: Step) -> Bool {
        guard let ri = rows.firstIndex(of: id.row), let ci = cols.firstIndex(of: id.col) else { return false }
        var r = ri, c = ci
        switch s {
        case .up, .enterUp: r -= 1
        case .down: r += 1
        case .enter:
            r += 1
            if r >= rows.count, let g = grow, let nr = g() { pending = ID(row: nr, col: id.col); return true }
        case .left: c -= 1
        case .right: c += 1
        case .next: c += 1; if c >= cols.count { c = 0; r += 1 }
        case .prev: c -= 1; if c < 0 { c = cols.count - 1; r -= 1 }
        }
        guard rows.indices.contains(r), cols.indices.contains(c) else { return true }
        let target = ID(row: rows[r], col: cols[c])
        guard fields[target]?.field != nil else { return true }       // 表頭只有部分欄可以改：沒有輸入框就不動
        focus(target)
        return true
    }
}

/// 晶面：打 111、1-10、10-10（負號＝數字上面一橫）就自動加括號；自己打了括號或其他寫法就照打的
enum HKL {
    static func isIndex(_ t: String) -> Bool {
        t.contains { $0.isNumber } && t.allSatisfy { $0.isNumber || "-− ,".contains($0) }
    }
    static func display(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard isIndex(t) else { return t }
        var out = "", bar = false
        for ch in t {
            if ch == "-" || ch == "−" { bar = true; continue }
            out.append(ch)
            if bar, ch.isNumber { out.append("\u{0305}"); bar = false }     // 上面一橫（組合字元）
        }
        return "(" + out + ")"
    }
    /// 點進去時框裡放的：拿掉自動加的括號
    static func raw(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("("), t.hasSuffix(")") {
            let inner = String(t.dropFirst().dropLast())
            if isIndex(inner) { return inner }
        }
        return t
    }
}

/// 表格的一格：外框由 SwiftUI 畫（白底細框；打字時強調色框；晶面平常灰底）
struct GridCellBox: View {
    @Binding var text: String
    let nav: GridNav
    let id: GridNav.ID
    let width: CGFloat?                             // nil：照可用的寬度伸展
    var align: NSTextAlignment = .right
    var hkl = false
    var font: NSFont = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    var prompt = ""
    @State private var focused = false

    var body: some View {
        let gray = hkl && !focused
        GridCell(text: $text, nav: nav, id: id, align: align, font: font, prompt: prompt,
                 display: hkl ? HKL.display : nil, raw: hkl ? HKL.raw : nil,
                 onFocus: { f in DispatchQueue.main.async { focused = f } })
            .padding(.horizontal, 6)
            .frame(minWidth: width ?? 0, maxWidth: width ?? .infinity)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(gray ? AnyShapeStyle(.quinary) : AnyShapeStyle(Color(nsColor: .textBackgroundColor)))
                .onTapGesture { nav.focus(id) })    // 點到框的空白處（字的外面）也進得去；點在字上照常放游標
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(focused ? AnyShapeStyle(Theme.focusLine)
                              : AnyShapeStyle(gray ? Color.clear : Color.primary.opacity(0.15)),
                              lineWidth: focused ? Theme.selectLine : 0.5)
                .allowsHitTesting(false))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

/// 一般的輸入框（設定裡的數字、軸範圍、角落文字、儀器名稱…）：和表格格子同一個樣子
/// （白底細框、打字時強調色框、Esc 改回原本的內容、點旁邊就結束），只是沒有方向鍵移動
struct AccentField: View {
    @Binding var text: String
    var prompt = ""
    var align: NSTextAlignment = .left
    var width: CGFloat? = nil
    var number = false
    @State private var nav = GridNav()

    var body: some View {
        GridCellBox(text: $text, nav: nav, id: .init(row: 0, col: 0), width: width, align: align,
                    font: number ? .monospacedDigitSystemFont(ofSize: 13, weight: .regular) : .systemFont(ofSize: 13), prompt: prompt)
    }
}

/// 真正的輸入框（AppKit）：才攔得到方向鍵、Return、Tab、Esc
struct GridCell: NSViewRepresentable {
    @Binding var text: String
    let nav: GridNav
    let id: GridNav.ID
    var align: NSTextAlignment = .right
    var font: NSFont = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    var prompt = ""
    var display: ((String) -> String)? = nil       // 沒在打字時怎麼顯示
    var raw: ((String) -> String)? = nil           // 點進去時框裡放什麼
    var onFocus: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> GridTextField {
        let f = GridTextField()
        f.isBordered = false; f.isBezeled = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = font; f.alignment = align
        f.lineBreakMode = .byClipping
        f.cell?.usesSingleLineMode = true; f.cell?.wraps = false; f.cell?.isScrollable = true
        if !prompt.isEmpty { f.placeholderString = prompt }
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.delegate = context.coordinator
        f.coordinator = context.coordinator
        f.stringValue = display?(text) ?? text
        nav.register(f, id)
        return f
    }

    func updateNSView(_ f: GridTextField, context: Context) {
        context.coordinator.parent = self
        // 字的顏色跟著面板的深淺（Zeiss 的設定面板是深色）：AppKit 的輸入框不會自己跟著 SwiftUI 換
        let dark = context.environment.colorScheme == .dark
        if (f.appearance?.name == .darkAqua) != dark { f.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        if f.alignment != align { f.alignment = align }
        if f.currentEditor() == nil {                 // 正在打字時不要蓋掉（游標會跳）
            let s = display?(text) ?? text
            if f.stringValue != s { f.stringValue = s }
        }
        nav.register(f, id)
    }

    static func dismantleNSView(_ f: GridTextField, coordinator: Coordinator) {
        coordinator.parent.nav.unregister(f, coordinator.parent.id)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: GridCell
        private var original = ""
        init(_ p: GridCell) { parent = p }

        func began(_ f: NSTextField) {
            original = parent.text
            let r = parent.raw?(parent.text) ?? parent.text
            if f.stringValue != r { f.stringValue = r }
            parent.onFocus(true)
        }
        func ended(_ f: NSTextField) {
            f.stringValue = parent.display?(parent.text) ?? parent.text
            parent.onFocus(false)
        }
        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            let nav = parent.nav, id = parent.id
            let len = (tv.string as NSString).length, r = tv.selectedRange()
            switch sel {
            case #selector(NSResponder.moveUp(_:)): return nav.move(id, .up)
            case #selector(NSResponder.moveDown(_:)): return nav.move(id, .down)
            // 左右：有選起來的字時第一下先把游標放到最左／最右（才能改數字裡的某一位），
            // 游標已經在最左／最右再按一下才換格；中間照常一格一格移游標
            case #selector(NSResponder.moveLeft(_:)):
                if r.length > 0 { tv.setSelectedRange(NSRange(location: r.location, length: 0)); return true }
                return r.location == 0 ? nav.move(id, .left) : false
            case #selector(NSResponder.moveRight(_:)):
                if r.length > 0 { tv.setSelectedRange(NSRange(location: r.location + r.length, length: 0)); return true }
                return r.location >= len ? nav.move(id, .right) : false
            case #selector(NSResponder.insertNewline(_:)):
                return nav.move(id, NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? .enterUp : .enter)
            case #selector(NSResponder.insertTab(_:)): return nav.move(id, .next)
            case #selector(NSResponder.insertBacktab(_:)): return nav.move(id, .prev)
            case #selector(NSResponder.cancelOperation(_:)):                // Esc：改回點進來時的內容，結束輸入
                parent.text = original
                control.stringValue = original
                control.window?.makeFirstResponder(nil)
                return true
            default: return false
            }
        }
    }
}

final class GridTextField: NSTextField {
    weak var coordinator: GridCell.Coordinator?
    override func becomeFirstResponder() -> Bool {
        coordinator?.began(self)                       // 先換成要編輯的內容，輸入框才拿到它
        return super.becomeFirstResponder()
    }
    override func textDidEndEditing(_ n: Notification) {
        super.textDidEndEditing(n)
        coordinator?.ended(self)
    }
}

/// 點到不是輸入框的地方（面板空白、按鈕、畫布）就結束輸入：游標不再留在框裡、打字也不會改到它
enum EditingResigner {
    private static var monitor: Any?
    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
            guard let w = e.window, w.firstResponder is NSTextView,
                  let hit = w.contentView?.hitTest(e.locationInWindow) else { return e }
            var v: NSView? = hit
            while let x = v {
                if x is NSTextView || x is NSTextField { return e }     // 點另一個輸入框：照系統的換過去
                v = x.superview
            }
            w.makeFirstResponder(nil)
            return e
        }
    }
}
