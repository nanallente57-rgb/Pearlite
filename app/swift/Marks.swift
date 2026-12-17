import SwiftUI

// 照片上的標註：點掃描（＋字準星＋編號）、線掃描（掃描線）、面掃描（框）、特殊位置（圈）、
// 指向顆粒或裂紋的箭頭（尾端寫物相）、文字（層的名稱）、分界線（反應層、物相交界）、量長度（層厚）。
// 存在 options["marks"]：每個標註的座標是原圖寬高的比例（平的 x, y, x, y…），裁切、拼版都不會跑掉。

struct PhotoMark: Codable, Equatable {
    var t: String                 // point line box ellipse arrow text trace measure
    var p: [Double]
    var s: String?                // 文字（可以用 $_{}$ 下標；化學式會自動下標）
    var c: String?                // 顏色（nil＝跟著全部）
    var a: Bool?                  // 線：終點畫箭頭（預設有）
    var d: Bool?                  // 虛線（框預設實線；圈、分界線預設虛線）
    var z: Bool?                  // 分界線：閉合成一塊區域
    var lw: String?               // 粗細：thin／normal／bold（nil＝跟著全部）
    var sz: String?               // 大小：small／normal／large（nil＝跟著全部）
    var r: String?                // 框的比例：free／photo／1:1／4:3／3:2／16:9
    var mag: Double?              // 框照倍率定大小（例如 500× 的照片裡框出 2000× 那一塊）
    var k: [Double]?              // 自動分界線的錨點（他點的位置，平的 x, y…）：線一定經過這些點；nil＝手動畫的
    var e: Bool?                  // 自動分界線：false＝只畫錨點之間（拖一段畫的）；nil＝畫到照片兩邊

    func pts(_ m: PhotoMeta) -> [CGPoint] {
        stride(from: 0, to: p.count - 1, by: 2).map { CGPoint(x: p[$0] * Double(m.w), y: p[$0 + 1] * Double(m.h)) }
    }

    mutating func setPts(_ q: [CGPoint], _ m: PhotoMeta) {
        let W = Double(m.w), H = Double(m.h)
        var out: [Double] = []
        for pt in q {
            out.append((Double(pt.x) / W * 1e5).rounded() / 1e5)
            out.append((Double(pt.y) / H * 1e5).rounded() / 1e5)
        }
        p = out
    }

    var dashed: Bool { d ?? (t == "ellipse" || t == "trace") }
    var isAuto: Bool { t == "trace" && !(k ?? []).isEmpty }

    func anchors(_ m: PhotoMeta) -> [CGPoint] {
        let a = k ?? []
        return stride(from: 0, to: a.count - 1, by: 2).map { CGPoint(x: a[$0] * Double(m.w), y: a[$0 + 1] * Double(m.h)) }
    }

    mutating func setAnchors(_ q: [CGPoint], _ m: PhotoMeta) {
        var out: [Double] = []
        for pt in q {
            out.append((Double(pt.x) / Double(m.w) * 1e5).rounded() / 1e5)
            out.append((Double(pt.y) / Double(m.h) * 1e5).rounded() / 1e5)
        }
        k = out.isEmpty ? nil : out
    }
    var arrowHead: Bool { a ?? true }
}

enum MarkTool: String, CaseIterable, Identifiable {
    case select, point, line, box, ellipse, arrow, text, trace, measure
    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: T("選取")
        case .point: T("點（點掃描）")
        case .line: T("線（線掃描）")
        case .box: T("框（面掃描、放大區域）")
        case .ellipse: T("圈（特殊位置）")
        case .arrow: T("箭頭（指物相、裂紋）")
        case .text: T("文字")
        case .trace: T("分界線")
        case .measure: T("量長度（層厚）")
        }
    }

    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .point: "plus.viewfinder"
        case .line: "line.diagonal.arrow"
        case .box: "rectangle"
        case .ellipse: "circle.dashed"
        case .arrow: "arrow.down.right"
        case .text: "textformat"
        case .trace: "point.topleft.down.to.point.bottomright.curvepath"
        case .measure: "arrow.up.and.down"
        }
    }

    var hint: String {
        switch self {
        case .select: T("點選標註後可移動、調整形狀，按 Delete 刪除")
        case .point: T("點一下放一個 EDS 點，自動編號")
        case .line: T("從起點拖到終點")
        case .box: T("拖出一個框，可以指定比例或倍率")
        case .ellipse: T("拖出一個圈")
        case .arrow: T("從要指的地方拖到寫字的位置")
        case .text: T("點一下放文字")
        case .trace: T("點一下交界自動描線，不對的地方再點一下修正；Esc 完成")
        case .measure: T("拖出要量的距離，長度自動標示")
        }
    }

    var short: String {
        switch self {
        case .select: T("選取"); case .point: T("點"); case .line: T("線"); case .box: T("框"); case .ellipse: T("圈")
        case .arrow: T("箭頭"); case .text: T("文字"); case .trace: T("分界線"); case .measure: T("量長度")
        }
    }

    static func of(_ t: String) -> MarkTool { MarkTool(rawValue: t) ?? .select }
}

enum MarkColor {
    static let all: [(String, String, Color)] = [
        ("white", T("白"), .white), ("black", T("黑"), .black), ("yellow", T("黃"), Color(hex: "#FFD400")),
        ("cyan", T("青"), Color(hex: "#3DDCFF")), ("magenta", T("洋紅"), Color(hex: "#FF4FD8")), ("red", T("紅"), Color(hex: "#FF3B30")),
    ]
    static func color(_ id: String?) -> Color { all.first { $0.0 == id }?.2 ?? .white }
}

/// 標註的粗細、大小（各三檔）和框的比例
enum MarkStyle {
    static let weights: [(String, String)] = [("thin", T("細")), ("normal", T("中")), ("bold", T("粗"))]
    static let sizes: [(String, String)] = [("small", T("小")), ("normal", T("中")), ("large", T("大"))]
    /// 粗細、大小並排的地方：英文的大小寫成 S、M、L，才放得下
    static let shortSizes: [(String, String)] = L10n.lang == "en" ? [("small", "S"), ("normal", "M"), ("large", "L")] : sizes
    static func name(_ id: String, _ list: [(String, String)]) -> String { list.first { $0.0 == id }?.1 ?? T("中") }
    static let ratios: [(String, String)] = [("free", T("自由")), ("photo", T("同照片")), ("1:1", "1:1"), ("4:3", "4:3"), ("3:2", "3:2"), ("16:9", "16:9")]
    // 檔位：細／小＝0、中＝1、粗／大＝2；單個標註自己調的存成相對全部的「+1」「-1」，全部變了跟著移，可以超出三檔
    static let lwLevels = ["thin": 0, "normal": 1, "bold": 2]
    static let szLevels = ["small": 0, "normal": 1, "large": 2]
    private static func at(_ t: [CGFloat], _ i: Int) -> CGFloat { t[max(0, min(t.count - 1, i + 2))] }
    static func lineFactor(level i: Int) -> CGFloat { at([0.35, 0.45, 0.6, 1.0, 1.5, 2.0, 2.6], i) }
    static func sizeFactor(level i: Int) -> CGFloat { at([0.55, 0.65, 0.8, 1.0, 1.3, 1.6, 1.9], i) }
    static func textFactor(level i: Int) -> CGFloat { at([0.68, 0.77, 0.86, 1.0, 1.21, 1.42, 1.64], i) }
    /// 單個標註相對全部差幾檔（舊的寫法 bold 這種＝相對 base）
    static func rel(_ v: String?, base: String, _ levels: [String: Int]) -> Int {
        guard let v, !v.isEmpty else { return 0 }
        if let l = levels[v] { return l - (levels[base] ?? 1) }
        return Int(v) ?? 0
    }
    static func relText(_ r: Int) -> String? { r == 0 ? nil : String(format: "%+d", r) }
    /// 選單裡的說明：「現在：比全部粗 1 檔」
    static func stepName(_ r: Int, weight: Bool) -> String {
        let s = weight ? (r > 0 ? T("比全部粗 \(r) 檔") : T("比全部細 \(-r) 檔")) : (r > 0 ? T("比全部大 \(r) 檔") : T("比全部小 \(-r) 檔"))
        return T("現在：\(s)（全部變了跟著移）")
    }

    /// 高÷寬；nil＝自由
    static func ratio(_ id: String?, _ m: PhotoMeta) -> CGFloat? {
        switch id ?? "free" {
        case "free": return nil
        case "photo":
            let c = m.content ?? [0, 0, m.w, m.scan_h ?? m.h]
            return CGFloat(c[3] - c[1]) / CGFloat(max(1, c[2] - c[0]))
        default:
            let p = (id ?? "").split(separator: ":").compactMap { Double($0) }
            return p.count == 2 && p[0] > 0 ? CGFloat(p[1] / p[0]) : nil
        }
    }
}

/// 標註的字：$…$ 照 matplotlib 寫法顯示；化學式的數字自動變下標（和引擎 formula_text 一樣）
enum MarkText {
    static let elements: Set<String> = Set("""
        H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn Ga Ge As Se Br Kr Rb Sr Y Zr \
        Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg Tl Pb Bi \
        Po At Rn Fr Ra Ac Th Pa U Np Pu Am
        """.split(separator: " ").map(String.init))

    static func plain(_ s: String) -> String {
        if s.contains("$") { return String(RichCodec.display(s).characters) }
        let sub: [Character: Character] = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", ".": "."]
        guard let re = try? NSRegularExpression(pattern: #"(?:[(\[]?[A-Z][a-z]?(?:,[A-Z][a-z]?)*[)\]]?\d*(?:\.\d+)?)+"#) else { return s }
        var out = s
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let r = Range(m.range, in: s) else { continue }
            let w = String(s[r])
            let symRe = try? NSRegularExpression(pattern: "[A-Z][a-z]?")
            let syms = (symRe?.matches(in: w, range: NSRange(w.startIndex..., in: w)) ?? []).compactMap { Range($0.range, in: w).map { String(w[$0]) } }
            guard syms.count >= 2, w.contains(where: \.isNumber), syms.allSatisfy(elements.contains) else { continue }
            var nw = ""
            var prev: Character = " "
            for ch in w {
                if (ch.isNumber || (ch == "." && prev.isNumber)) && (prev.isLetter || prev == ")" || prev == "]" || prev.isNumber || prev == ".") {
                    nw.append(sub[ch] ?? ch)
                } else { nw.append(ch) }
                prev = ch
            }
            out.replaceSubrange(Range(m.range, in: out)!, with: nw)
        }
        return out
    }
}

/// 標註畫面的狀態：標註表、選了哪一個、正在畫的那一個
@MainActor
final class MarkModel: ObservableObject {
    @Published var marks: [PhotoMark] = []
    @Published var selected: Int?
    @Published var tool: MarkTool = .select { didSet { if tool != .trace { autoEdit = nil } } }
    @Published var autoEdit: Int?                 // 正在修正的自動分界線：再點交界上別的地方＝線也經過那裡
    @Published var draft: PhotoMark?              // 拖的時候正在畫的
    @Published var trace: [CGPoint] = []          // 分界線：已經點了的點（原圖像素）
    @Published var justCreated: Int?              // 剛畫好的（文字框自動拿到游標）
    @Published var autoTrace = UserDefaults.standard.object(forKey: "markAutoTrace") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoTrace, forKey: "markAutoTrace") }
    }
    @Published var boxRatio = UserDefaults.standard.string(forKey: "markBoxRatio") ?? "photo" {
        didSet { UserDefaults.standard.set(boxRatio, forKey: "markBoxRatio") }
    }
    @Published var tracing = false                // 正在自動找交界
    var grab: (index: Int, handle: Int?, start: CGPoint, orig: [CGPoint])?
    var grabAnchors: [CGPoint] = []               // 拖自動分界線時：錨點原本的位置

    var defaultWeight = "normal"
    var defaultSize = "normal"

    func load(_ store: Store) {
        defaultWeight = store.doc?.options["mark_lw"]?.string ?? "normal"
        defaultSize = store.doc?.options["mark_size"]?.string ?? "normal"
        var out: [PhotoMark] = []
        if case .array(let a)? = store.doc?.options["marks"] {
            for v in a {
                if let data = try? JSONEncoder().encode(v), let m = try? JSONDecoder().decode(PhotoMark.self, from: data), !m.p.isEmpty {
                    out.append(m)
                }
            }
        }
        // 舊的「掃描線」：併進標註（一條線）
        if case .array(let v)? = store.doc?.options["scanline"], v.count == 4, !out.contains(where: { $0.t == "line" }) {
            out.append(PhotoMark(t: "line", p: v.compactMap(\.number), c: store.doc?.options["scanline_color"]?.string ?? "yellow",
                                 a: store.doc?.options["scanline_arrow"]?.bool ?? false))
        }
        for i in out.indices {                                // 舊的單個標註（bold 這種）換成相對全部的檔數（全部變了跟著移）
            if let v = out[i].lw, MarkStyle.lwLevels[v] != nil { out[i].lw = MarkStyle.relText(MarkStyle.rel(v, base: defaultWeight, MarkStyle.lwLevels)) }
            if let v = out[i].sz, MarkStyle.szLevels[v] != nil { out[i].sz = MarkStyle.relText(MarkStyle.rel(v, base: defaultSize, MarkStyle.szLevels)) }
        }
        marks = out
        if let i = store.selectedMark, marks.indices.contains(i) { selected = i; tool = .select }
        store.selectedMark = nil
    }

    func save(_ store: Store) {
        let enc = marks.compactMap { m -> JSONValue? in
            guard let d = try? JSONEncoder().encode(m) else { return nil }
            return try? JSONDecoder().decode(JSONValue.self, from: d)
        }
        var kv: [String: JSONValue] = ["marks": enc.isEmpty ? .null : .array(enc)]
        if store.doc?.options["scanline"].map({ $0 != .null }) == true { kv["scanline"] = .null; kv["scanline_arrow"] = .null }
        store.setOptions(kv)
    }

    func add(_ m: PhotoMark, _ store: Store) {
        marks.append(m)
        selected = marks.count - 1
        justCreated = selected
        save(store)
    }

    func remove(_ store: Store) {
        guard let i = selected, marks.indices.contains(i) else { return }
        marks.remove(at: i)
        selected = nil
        save(store)
    }

    /// 點在哪個標註上（從最上面的開始找）；tol＝原圖像素
    func hit(_ q: CGPoint, _ m: PhotoMeta, tol: CGFloat) -> Int? {
        for i in marks.indices.reversed() {
            let mk = marks[i], ps = mk.pts(m)
            guard let p0 = ps.first else { continue }
            switch mk.t {
            case "point":
                if hypot(q.x - p0.x, q.y - p0.y) < tol * 1.6 { return i }
            case "text":
                let n = CGFloat(max(1, MarkText.plain(mk.s ?? "").count))
                if abs(q.x - p0.x) < n * tol * 0.55 + tol, abs(q.y - p0.y) < tol * 1.3 { return i }
            case "box", "ellipse":
                guard ps.count >= 2 else { continue }
                let r = CGRect(x: min(ps[0].x, ps[1].x), y: min(ps[0].y, ps[1].y), width: abs(ps[1].x - ps[0].x), height: abs(ps[1].y - ps[0].y))
                if r.insetBy(dx: -tol, dy: -tol).contains(q) { return i }
            default:
                var segs = Array(zip(ps, ps.dropFirst()))
                if mk.z == true, let l = ps.last { segs.append((l, p0)) }
                if segs.contains(where: { PhotoScanEditor.segmentDistance(q, $0.0, $0.1) < tol }) { return i }
            }
        }
        return nil
    }

    /// 選取的標註可以拖的小圓點（原圖像素）
    func handles(_ i: Int, _ m: PhotoMeta) -> [CGPoint] {
        guard marks.indices.contains(i) else { return [] }
        let mk = marks[i], ps = mk.pts(m)
        switch mk.t {
        case "point", "text": return []
        case "box", "ellipse":
            guard ps.count >= 2 else { return [] }
            return [ps[0], CGPoint(x: ps[1].x, y: ps[0].y), ps[1], CGPoint(x: ps[0].x, y: ps[1].y)]
        case "trace" where mk.isAuto: return mk.anchors(m)          // 自動畫的：只有錨點能拖（放開後重新沿著交界畫）
        default: return ps
        }
    }

    /// 拖小圓點：改形狀
    func reshape(_ i: Int, handle h: Int, to q: CGPoint, orig: [CGPoint], _ m: PhotoMeta, k: CGFloat) {
        var mk = marks[i]
        var ps = orig
        if mk.isAuto {                                     // 拖錨點：先只移錨點，放開後重畫
            guard ps.indices.contains(h) else { return }
            ps[h] = q
            mk.setAnchors(ps, m)
            marks[i] = mk
            return
        }
        if mk.t == "box" || mk.t == "ellipse" {
            guard ps.count >= 2 else { return }
            if mk.t == "box", let r = MarkStyle.ratio(mk.r, m) {          // 照比例：對角固定，寬決定高
                let corners = [ps[0], CGPoint(x: ps[1].x, y: ps[0].y), ps[1], CGPoint(x: ps[0].x, y: ps[1].y)]
                let fixed = corners[(h + 2) % 4]
                let W = max(8, max(abs(q.x - fixed.x), abs(q.y - fixed.y) / r))
                let nq = CGPoint(x: fixed.x + (q.x >= fixed.x ? W : -W), y: fixed.y + (q.y >= fixed.y ? W * r : -W * r))
                ps = [fixed, nq]
                mk.mag = nil
            } else {
                if h == 0 || h == 3 { ps[0].x = q.x } else { ps[1].x = q.x }
                if h == 0 || h == 1 { ps[0].y = q.y } else { ps[1].y = q.y }
                mk.mag = nil
            }
        } else if ps.indices.contains(h) {
            var q = q
            if ["line", "measure"].contains(mk.t), ps.count == 2 {            // 接近水平、垂直就拉正
                let o = ps[1 - h]
                if abs(q.y - o.y) < 6 / k { q.y = o.y } else if abs(q.x - o.x) < 6 / k { q.x = o.x }
            }
            ps[h] = q
        }
        mk.setPts(ps, m)
        marks[i] = mk
    }

    func move(_ i: Int, by d: CGPoint, orig: [CGPoint], _ m: PhotoMeta, origAnchors: [CGPoint] = []) {
        var mk = marks[i]
        mk.setPts(orig.map { CGPoint(x: $0.x + d.x, y: $0.y + d.y) }, m)
        if mk.isAuto, !origAnchors.isEmpty { mk.setAnchors(origAnchors.map { CGPoint(x: $0.x + d.x, y: $0.y + d.y) }, m) }
        marks[i] = mk
    }

    func finishTrace(_ store: Store, _ m: PhotoMeta, closed: Bool = false) {
        defer { trace = [] }
        guard trace.count >= 2 else { return }
        var mk = PhotoMark(t: "trace", p: [])
        mk.setPts(trace, m)
        if closed { mk.z = true }
        add(mk, store)
    }

    // ── 拖曳：選取工具＝選、移動、改形狀；其他工具＝畫新的 ─────────────────────
    func dragChanged(_ v: DragGesture.Value, k: CGFloat, m: PhotoMeta) {
        let q = CGPoint(x: v.location.x / k, y: v.location.y / k)
        let s0 = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
        switch tool {
        case .select:
            if grab == nil {
                if let i = selected, let h = handles(i, m).firstIndex(where: { hypot($0.x - s0.x, $0.y - s0.y) < 10 / k }) {
                    grab = (i, h, s0, marks[i].isAuto ? marks[i].anchors(m) : marks[i].pts(m))
                } else if let i = hit(s0, m, tol: 8 / k) {
                    selected = i; justCreated = nil
                    grab = (i, nil, s0, marks[i].pts(m))
                    grabAnchors = marks[i].anchors(m)
                } else {
                    selected = nil; justCreated = nil
                    grab = (-1, nil, s0, [])
                }
            }
            guard let g = grab, g.index >= 0, marks.indices.contains(g.index) else { return }
            if let h = g.handle { reshape(g.index, handle: h, to: q, orig: g.orig, m, k: k) }
            else { move(g.index, by: CGPoint(x: q.x - g.start.x, y: q.y - g.start.y), orig: g.orig, m, origAnchors: grabAnchors) }
        case .trace where autoTrace:                       // 自動：拖的時候先畫一條直線示意
            var mk = PhotoMark(t: "trace", p: [])
            mk.setPts([s0, q], m)
            draft = mk
        case .line, .box, .ellipse, .arrow, .measure:
            var e = q
            if tool == .line || tool == .measure {
                if abs(e.y - s0.y) < 6 / k { e.y = s0.y } else if abs(e.x - s0.x) < 6 / k { e.x = s0.x }
            }
            if tool == .box, let r = MarkStyle.ratio(boxRatio, m) {      // 框照比例：高跟著寬（往拖的方向）
                let w = abs(e.x - s0.x), h = abs(e.y - s0.y)
                let W = max(w, h / r)
                e = CGPoint(x: s0.x + (e.x >= s0.x ? W : -W), y: s0.y + (e.y >= s0.y ? W * r : -W * r))
            }
            var mk = PhotoMark(t: tool.rawValue, p: [])
            mk.setPts([s0, e], m)
            if tool == .box { mk.r = boxRatio == "free" ? nil : boxRatio }
            draft = mk
        default:
            break
        }
    }

    /// 放開：選取工具存起來；畫的工具新增一個。回傳要不要把游標放進文字框
    @discardableResult
    func dragEnded(_ v: DragGesture.Value, k: CGFloat, m: PhotoMeta, store: Store) -> Bool {
        let q = CGPoint(x: v.location.x / k, y: v.location.y / k)
        let s0 = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
        let moved = hypot(q.x - s0.x, q.y - s0.y) > 4 / k
        defer { grab = nil; draft = nil }
        switch tool {
        case .select:
            if let g = grab, g.index >= 0, moved {
                if g.handle != nil, marks.indices.contains(g.index), marks[g.index].isAuto {     // 拖了錨點：沿著交界重畫
                    let mk = marks[g.index], i = g.index
                    Task { await runTrace(anchors: mk.anchors(m), extend: mk.e ?? true, replace: i, m: m, store: store) }
                } else { save(store) }
            }
            return false
        case .point:
            var mk = PhotoMark(t: "point", p: [])
            mk.setPts([q], m)
            add(mk, store)
            return false
        case .text:
            var mk = PhotoMark(t: "text", p: [], s: "")
            mk.setPts([q], m)
            marks.append(mk); selected = marks.count - 1; justCreated = selected      // 先不存：打了字才算
            return true
        case .trace where autoTrace:
            guard !tracing else { return false }
            let more = moved ? [s0, q] : [q]
            if let i = autoEdit, marks.indices.contains(i), marks[i].isAuto {     // 修正：線也要經過這裡
                let mk = marks[i]
                Task { await runTrace(anchors: mk.anchors(m) + more, extend: mk.e ?? true, replace: i, m: m, store: store) }
            } else {
                Task { await runTrace(anchors: more, extend: !moved, replace: nil, m: m, store: store) }
            }
            return false
        case .trace:
            if trace.count >= 3, let f = trace.first, hypot(q.x - f.x, q.y - f.y) < 10 / k { finishTrace(store, m, closed: true) }
            else if trace.count >= 2, let l = trace.last, hypot(q.x - l.x, q.y - l.y) < 10 / k { finishTrace(store, m) }
            else { trace.append(q) }
            return false
        case .arrow where !moved:                              // 只點一下：尖端在這裡，尾端往左上一段
            var mk = PhotoMark(t: "arrow", p: [])
            mk.setPts([s0, CGPoint(x: s0.x - 46 / k, y: s0.y - 34 / k)], m)
            add(mk, store)
            return true
        default:
            guard moved, var mk = draft else { return false }
            if tool == .line { mk.a = true }
            add(mk, store)
            return tool == .arrow || tool == .box || tool == .ellipse
        }
    }

    /// 自動沿著交界畫分界線（引擎找）：錨點一個＝從那裡畫到兩邊；拖一段＝兩點之間；
    /// 修正＝多一個錨點，線一定經過每個錨點。replace＝改掉這一條（不然新增一條，並進入修正）
    func runTrace(anchors: [CGPoint], extend: Bool, replace: Int?, m: PhotoMeta, store: Store) async {
        guard let path = store.photoPath, !anchors.isEmpty else { return }
        let c = m.content ?? [0, 0, m.w, m.scan_h ?? m.h]
        let W = Double(m.w), H = Double(m.h)
        let req: [String: Any] = ["cmd": "trace_edge", "path": path, "extend": extend,
                                  "pts": anchors.map { [Double($0.x) / W, Double($0.y) / H] },
                                  "area": [Double(c[0]) / W, Double(c[1]) / H, Double(c[2]) / W, Double(c[3]) / H]]
        tracing = true
        defer { tracing = false }
        guard let reply = try? await store.engine.request(req), let pts = reply["points"] as? [[Double]], pts.count >= 2 else {
            store.message = T("這裡找不到明顯的交界：可以關掉「自動找交界」一下一下點")
            return
        }
        if let i = replace, marks.indices.contains(i) {
            marks[i].p = pts.flatMap { $0 }
            marks[i].setAnchors(anchors, m)
            selected = i
            save(store)
        } else {
            var mk = PhotoMark(t: "trace", p: pts.flatMap { $0 })
            mk.setAnchors(anchors, m)
            if !extend { mk.e = false }
            add(mk, store)
            justCreated = nil
            if tool == .trace { autoEdit = selected }
        }
    }

    /// 修正中按 ⌫：拿掉最後點的那個錨點，重畫（只剩一個就整條刪掉）
    func removeLastAnchor(_ m: PhotoMeta, store: Store) {
        guard let i = autoEdit, marks.indices.contains(i) else { return }
        let a = marks[i].anchors(m)
        if a.count <= 1 || (marks[i].e == false && a.count <= 2) { selected = i; remove(store); autoEdit = nil; return }
        let mk = marks[i]
        Task { await runTrace(anchors: Array(a.dropLast()), extend: mk.e ?? true, replace: i, m: m, store: store) }
    }

    /// 框對準另一張照片拍的位置（放大照片、面掃的照片）：引擎在這張裡找那張（照倍率縮放後比對）
    func locate(_ i: Int, small: String, smallMag: Double?, m: PhotoMeta, store: Store) async {
        guard let big = store.photoPath, marks.indices.contains(i) else { return }
        tracing = true
        defer { tracing = false }
        let reply = try? await store.engine.request(["cmd": "locate_photo", "big": big, "small": small])
        guard let f = reply?["found"] as? [String: Any], let b = f["box"] as? [Double], b.count == 4, marks.indices.contains(i) else {
            store.message = T("在這張照片裡找不到那張照片拍的地方（可能不是同一個位置，或倍率差太多）")
            return
        }
        marks[i].setPts([CGPoint(x: b[0] * Double(m.w), y: b[1] * Double(m.h)), CGPoint(x: b[2] * Double(m.w), y: b[3] * Double(m.h))], m)
        marks[i].r = nil
        marks[i].mag = smallMag
        selected = i
        save(store)
        store.message = T("已對準那張照片拍的範圍")
    }

    /// 框照倍率定大小：框寬＝原圖寬 × 原倍率 ÷ 想要的倍率（不知道原倍率就照比例尺換算），高照比例；中心不動
    func setBoxMag(_ i: Int, _ mag: Double?, m: PhotoMeta, store: Store) {
        guard marks.indices.contains(i), marks[i].t == "box" else { return }
        marks[i].mag = mag
        guard let mag, mag > 0 else { save(store); return }
        var w: CGFloat
        if let own = store.photoMag(m) { w = CGFloat(Double(m.w) * own / mag) }
        else if let s = store.pixelScale { w = CGFloat(store.refMM * 1e6 / (mag * s.nm)) }
        else { save(store); return }
        let ps = marks[i].pts(m)
        guard ps.count >= 2 else { return }
        let cur = CGRect(x: min(ps[0].x, ps[1].x), y: min(ps[0].y, ps[1].y), width: abs(ps[1].x - ps[0].x), height: abs(ps[1].y - ps[0].y))
        let r = MarkStyle.ratio(marks[i].r ?? "photo", m) ?? (cur.height / max(cur.width, 1))
        w = min(w, CGFloat(m.w))
        let h = w * r
        let x0 = min(max(0, cur.midX - w / 2), CGFloat(m.w) - w), y0 = min(max(0, cur.midY - h / 2), CGFloat(m.h) - h)
        marks[i].setPts([CGPoint(x: x0, y: y0), CGPoint(x: x0 + w, y: y0 + h)], m)
        if marks[i].r == nil { marks[i].r = "photo" }
        save(store)
        if CGFloat(Double(m.w) * (store.photoMag(m) ?? mag) / mag) > CGFloat(m.w) { store.message = T("這張照片本身的倍率就比這個高") }
    }

    /// 方向鍵微調選取的標註（原圖像素）
    func nudge(_ dx: CGFloat, _ dy: CGFloat, _ m: PhotoMeta, store: Store) {
        guard let i = selected, marks.indices.contains(i) else { return }
        let o = marks[i].pts(m)
        move(i, by: CGPoint(x: dx, y: dy), orig: o, m)
        save(store)
    }

    /// 取消選取時：空的文字標註不要留
    func deselect(_ store: Store) {
        if let i = selected, marks.indices.contains(i), marks[i].t == "text", (marks[i].s ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            marks.remove(at: i)
            save(store)
        }
        selected = nil
    }
}

/// 標註畫面上的樣子（編輯用；成品圖是引擎畫的，樣子一樣）
struct MarkOverlay: View {
    @ObservedObject var mk: MarkModel
    let meta: PhotoMeta
    let k: CGFloat
    let nm: Double?

    var body: some View {
        Canvas { ctx, _ in
            for (i, m) in mk.marks.enumerated() { draw(m, &ctx, selected: i == mk.selected, index: i) }
            if let d = mk.draft { draw(d, &ctx, selected: false, index: -1) }
            if !mk.trace.isEmpty {
                var p = Path()
                p.addLines(mk.trace.map { sc($0) })
                ctx.stroke(p, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                for q in mk.trace { dot(sc(q), &ctx) }
            }
            if let i = mk.selected {
                for h in mk.handles(i, meta) { dot(sc(h), &ctx) }
            }
        }
        .allowsHitTesting(false)
    }

    private func sc(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * k, y: q.y * k) }

    private func dot(_ q: CGPoint, _ ctx: inout GraphicsContext) {
        let r = CGRect(x: q.x - 4.5, y: q.y - 4.5, width: 9, height: 9)
        ctx.fill(Path(ellipseIn: r), with: .color(.white))
        ctx.stroke(Path(ellipseIn: r), with: .color(.accentColor), lineWidth: 1.5)
    }

    private func head(_ tip: CGPoint, from: CGPoint, size: CGFloat = 8) -> Path {
        let ang = atan2(tip.y - from.y, tip.x - from.x)
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: tip.x - size * cos(ang - 0.38), y: tip.y - size * sin(ang - 0.38)))
        p.addLine(to: CGPoint(x: tip.x - size * cos(ang + 0.38), y: tip.y - size * sin(ang + 0.38)))
        p.closeSubpath()
        return p
    }

    private func draw(_ m: PhotoMark, _ ctx: inout GraphicsContext, selected: Bool, index: Int) {
        let col = MarkColor.color(m.c ?? "white")
        let ps = m.pts(meta).map { sc($0) }
        guard let p0 = ps.first else { return }
        var c = ctx
        c.addFilter(.shadow(color: .black.opacity(0.7), radius: 0.8))
        if selected {                                      // 選取的：後面墊一圈強調色
            var g = ctx
            g.addFilter(.blur(radius: 2))
            g.stroke(shape(m, ps), with: .color(.accentColor.opacity(0.9)), lineWidth: 5)
        }
        let lwl = (MarkStyle.lwLevels[mk.defaultWeight] ?? 1) + MarkStyle.rel(m.lw, base: mk.defaultWeight, MarkStyle.lwLevels)
        let szl = (MarkStyle.szLevels[mk.defaultSize] ?? 1) + MarkStyle.rel(m.sz, base: mk.defaultSize, MarkStyle.szLevels)
        let lf = MarkStyle.lineFactor(level: lwl), sf = MarkStyle.sizeFactor(level: szl)
        let lw = 1.5 * lf
        let style = StrokeStyle(lineWidth: lw, lineCap: .butt, lineJoin: .round, dash: m.dashed ? [5, 3] : [])
        let font = Font.system(size: 12 * MarkStyle.textFactor(level: szl))
        func label(_ s: String, _ at: CGPoint, _ anchor: UnitPoint) {
            c.draw(Text(MarkText.plain(s)).font(font).foregroundColor(col), at: at, anchor: anchor)
        }
        switch m.t {
        case "point":
            var p = Path()
            let r = 6 * sf
            p.move(to: CGPoint(x: p0.x - r, y: p0.y)); p.addLine(to: CGPoint(x: p0.x + r, y: p0.y))
            p.move(to: CGPoint(x: p0.x, y: p0.y - r)); p.addLine(to: CGPoint(x: p0.x, y: p0.y + r))
            c.stroke(p, with: .color(col), lineWidth: lw)
            let n = mk.marks.prefix(max(0, index) + (index < 0 ? 0 : 1)).filter { $0.t == "point" }.count
            label((m.s ?? "").isEmpty ? "\(max(n, 1))" : m.s!, CGPoint(x: p0.x + r + 1, y: p0.y - 3), .bottomLeading)
        case "text":
            label((m.s ?? "").isEmpty ? T("文字") : m.s!, p0, .center)
        case "line", "arrow", "measure":
            guard ps.count >= 2 else { return }
            let (a, b) = (ps[0], ps[1])
            var p = Path(); p.move(to: a); p.addLine(to: b)
            c.stroke(p, with: .color(col), style: m.t == "line" ? style : StrokeStyle(lineWidth: lw))
            if m.t == "line", m.arrowHead { c.fill(head(b, from: a, size: 8 * sf), with: .color(col)) }
            if m.t == "arrow" {
                c.fill(head(a, from: b, size: 9 * sf), with: .color(col))
                if let s = m.s, !s.isEmpty {
                    let dx = b.x - a.x, dy = b.y - a.y
                    let ax: CGFloat = dx > abs(dy) * 0.4 ? 0 : (-dx > abs(dy) * 0.4 ? 1 : 0.5)
                    let ay: CGFloat = dy > abs(dx) * 0.4 ? 0 : (-dy > abs(dx) * 0.4 ? 1 : 0.5)
                    label(s, b, UnitPoint(x: ax, y: ay))
                }
            }
            if m.t == "measure" {
                c.fill(head(a, from: b, size: 8 * sf), with: .color(col)); c.fill(head(b, from: a, size: 8 * sf), with: .color(col))
                var s = m.s ?? ""
                if s.isEmpty, let nm {
                    let v = Double(hypot(b.x - a.x, b.y - a.y) / k) * nm
                    s = v >= 1e6 ? String(format: "%.3g mm", v / 1e6) : (v >= 1e3 ? String(format: "%.3g μm", v / 1e3) : String(format: "%.3g nm", v))
                }
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                let vertical = abs(b.x - a.x) < abs(b.y - a.y)
                label(s, CGPoint(x: mid.x + (vertical ? 5 : 0), y: mid.y - (vertical ? 0 : 4)), vertical ? .leading : .bottom)
            }
            if m.t == "line", let s = m.s, !s.isEmpty { label(s, CGPoint(x: a.x, y: a.y - 4), .bottom) }
        case "box", "ellipse":
            c.stroke(shape(m, ps), with: .color(col), style: style)
            if let s = m.s, !s.isEmpty, ps.count >= 2 {
                let r = CGRect(x: min(ps[0].x, ps[1].x), y: min(ps[0].y, ps[1].y), width: abs(ps[1].x - ps[0].x), height: abs(ps[1].y - ps[0].y))
                if m.t == "box" { label(s, CGPoint(x: r.minX, y: r.minY - 2), .bottomLeading) }
                else { label(s, CGPoint(x: r.midX + r.width * 0.36 + 3, y: r.midY - r.height * 0.36 - 3), .bottomLeading) }
            }
        case "trace":
            c.stroke(shape(m, ps), with: .color(col), style: style)
            if let s = m.s, !s.isEmpty, let l = ps.last { label(s, CGPoint(x: l.x + 5, y: l.y), .leading) }
        default:
            break
        }
    }

    private func shape(_ m: PhotoMark, _ ps: [CGPoint]) -> Path {
        var p = Path()
        guard let p0 = ps.first else { return p }
        switch m.t {
        case "box", "ellipse":
            guard ps.count >= 2 else { return p }
            let r = CGRect(x: min(ps[0].x, ps[1].x), y: min(ps[0].y, ps[1].y), width: abs(ps[1].x - ps[0].x), height: abs(ps[1].y - ps[0].y))
            return m.t == "box" ? Path(r) : Path(ellipseIn: r)
        case "point":
            p.addEllipse(in: CGRect(x: p0.x - 7, y: p0.y - 7, width: 14, height: 14))
        case "text":
            p.addRoundedRect(in: CGRect(x: p0.x - 20, y: p0.y - 9, width: 40, height: 18), cornerSize: CGSize(width: 4, height: 4))
        default:
            p.addLines(ps)
            if m.z == true { p.closeSubpath() }
        }
        return p
    }
}

/// 標註的工具列（照片編輯畫面的第二、三排）
struct MarkToolbar: View {
    @ObservedObject var mk: MarkModel
    let meta: PhotoMeta?
    var importLine: (URL) -> Void
    var onDone: () -> Void = {}
    @EnvironmentObject var store: Store
    @State private var labelText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("", selection: Binding(get: { mk.tool }, set: { t in
                    if let m = meta, mk.tool == .trace, !mk.trace.isEmpty { mk.finishTrace(store, m) }
                    mk.tool = t
                    if t != .select { mk.deselect(store) }
                })) {
                    ForEach(MarkTool.allCases) { t in
                        Image(systemName: t.icon).help(t.title).tag(t)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Text(mk.tool.short).foregroundStyle(.secondary).fixedSize()
                Spacer(minLength: 4)
            }
            .frame(height: 24)
            // 第二排：這個工具（或選取的標註）才有的設定。高度固定，換工具時照片不會被擠得變大變小
            HStack(spacing: 10) {
                let selT = mk.selected.flatMap { mk.marks[safe: $0]?.t }
                if mk.tool == .trace {
                    Toggle(T("自動找交界"), isOn: $mk.autoTrace).toggleStyle(.checkbox).fixedSize()
                        .help(T("開啟時沿著照片的明暗自動描出交界"))
                    if mk.tracing { ProgressView().controlSize(.small) }
                    if mk.autoEdit != nil {
                        Button(T("完成修正")) { mk.tool = .select; onDone() }.fixedSize()
                            .help(T("修正中：線不對的地方點一下，線就改成經過那裡；⌫ 取消上一點；Esc 或 Return 也是完成"))
                    }
                } else if mk.tool == .box || selT == "box" {
                    Text(T("比例")).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: Binding(get: {
                        if let i = mk.selected, mk.marks[safe: i]?.t == "box" { return mk.marks[i].r ?? "free" }
                        return mk.boxRatio
                    }, set: { v in
                        mk.boxRatio = v
                        if let i = mk.selected, mk.marks[safe: i]?.t == "box", let m = meta {
                            mk.marks[i].r = v == "free" ? nil : v
                            if let r = MarkStyle.ratio(v, m) {                 // 現在的框改成這個比例（寬不變、中心不動）
                                let ps = mk.marks[i].pts(m)
                                let cx = (ps[0].x + ps[1].x) / 2, cy = (ps[0].y + ps[1].y) / 2, w = abs(ps[1].x - ps[0].x)
                                mk.marks[i].setPts([CGPoint(x: cx - w / 2, y: cy - w * r / 2), CGPoint(x: cx + w / 2, y: cy + w * r / 2)], m)
                            }
                            mk.save(store)
                        }
                    })) { ForEach(MarkStyle.ratios, id: \.0) { Text($0.1).tag($0.0) } }
                    .labelsHidden().fixedSize()
                    .help(T("局部放大的框選「同照片」：同一台儀器拍的放大照片和這張比例一樣"))
                    if let i = mk.selected, mk.marks[safe: i]?.t == "box" {
                        NumberField(value: mk.marks[i].mag, prompt: T("倍率"), width: 58) { v in
                            if let m = meta { mk.setBoxMag(i, v, m: m, store: store) }
                        }
                        .help(T("打放大照片的倍率（例如 2000）：框就照倍率定大小，標出那張照片拍的範圍"))
                        Text("×").foregroundStyle(.secondary).fixedSize()
                        Menu(T("找位置")) {
                            let docs = store.docs(ofTemplate: "photo").filter { store.photoPath(ofRef: $0.ref) != store.photoPath }
                            if !docs.isEmpty { Section(T("圖庫")) {
                                ForEach(docs, id: \.ref) { d in
                                    Button(d.name) {
                                        guard let m = meta, let p = store.photoPath(ofRef: d.ref) else { return }
                                        Task { await mk.locate(i, small: p, smallMag: nil, m: m, store: store) }
                                    }
                                }
                            } }
                            Button(T("選擇照片檔…")) {
                                Store.pickPhoto { u in
                                    guard let m = meta else { return }
                                    Task { await mk.locate(i, small: u.path, smallMag: nil, m: m, store: store) }
                                }
                            }
                        }
                        .fixedSize()
                        .help(T("選放大照片（或面掃的照片）：Pearlite 在這張照片裡找它拍的地方，框直接對準（照倍率縮放後比對）"))
                        if mk.tracing { ProgressView().controlSize(.small) }
                    }
                } else if mk.tool == .line || selT == "line" {
                    Menu(T("從線掃圖帶入")) {
                        let docs = store.linescanDocs()
                        if docs.isEmpty { Text(T("圖庫裡沒有線掃圖")).foregroundStyle(.secondary) }
                        ForEach(docs, id: \.self) { u in
                            Button(u.pearliteName) { importLine(u) }
                        }
                    }
                    .fixedSize()
                    .help(T("用某張線掃圖上設好的掃描線（同一張照片時位置完全一樣）"))
                }
                Spacer(minLength: 0)
            }
            .frame(height: 24)
            HStack(spacing: 10) {
                if let i = mk.selected, mk.marks.indices.contains(i) {
                    selectedRow(i)
                } else {
                    Text(T("全部")).foregroundStyle(.secondary).fixedSize()
                    colorDots(current: store.currentChoice("mark_color").isEmpty ? "auto" : store.currentChoice("mark_color"),
                              allowAuto: true) { store.setOption("mark_color", $0 == "auto" ? .null : .string($0)) }
                    styleSegments(weight: mk.defaultWeight, size: mk.defaultSize,
                                  setWeight: { v in mk.defaultWeight = v; store.setOption("mark_lw", v == "normal" ? .null : .string(v)); mk.objectWillChange.send() },
                                  setSize: { v in mk.defaultSize = v; store.setOption("mark_size", v == "normal" ? .null : .string(v)); mk.objectWillChange.send() })
                    Spacer(minLength: 0)
                    if !mk.marks.isEmpty {
                        Text(T("\(mk.marks.count) 個")).foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            .frame(minHeight: 24)
        }
        .onChange(of: mk.selected) { labelText = mk.selected.flatMap { mk.marks.indices.contains($0) ? mk.marks[$0].s : nil } ?? "" }
        .onAppear { labelText = mk.selected.flatMap { mk.marks.indices.contains($0) ? mk.marks[$0].s : nil } ?? "" }
    }

    @ViewBuilder private func selectedRow(_ i: Int) -> some View {
        let m = mk.marks[i]
        Text(MarkTool.of(m.t).short).fontWeight(.medium).fixedSize()
        RichField(text: Binding(get: { labelText }, set: { v in
            labelText = v
            guard mk.marks.indices.contains(i) else { return }
            mk.marks[i].s = v.isEmpty ? nil : v
            if m.t == "text", v.isEmpty { return }
            mk.save(store)
        }), placeholder: placeholder(m), fontSize: 13, autoFocus: mk.justCreated == i && ["text", "arrow", "box", "ellipse"].contains(m.t),
           commit: { mk.justCreated = nil; onDone() })
        .id(i)
        .frame(minWidth: 90, idealWidth: 140, maxWidth: 150, minHeight: 22, maxHeight: 22)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
        if m.t == "line" {
            Toggle(T("箭頭"), isOn: Binding(get: { m.arrowHead }, set: { mk.marks[i].a = $0; mk.save(store) }))
                .toggleStyle(.checkbox).fixedSize().help(T("終點畫箭頭（掃描方向）"))
        }
        if ["line", "box", "ellipse", "trace"].contains(m.t) {
            Toggle(T("虛線"), isOn: Binding(get: { m.dashed }, set: { mk.marks[i].d = $0; mk.save(store) })).toggleStyle(.checkbox).fixedSize()
        }
        if m.t == "trace" {
            Toggle(T("閉合"), isOn: Binding(get: { m.z ?? false }, set: { mk.marks[i].z = $0 ? true : nil; mk.save(store) }))
                .toggleStyle(.checkbox).fixedSize().help(T("頭尾接起來，圈出一塊區域（例如斷口的疲勞區、瞬斷區）"))
            if m.isAuto, mk.autoEdit != i {
                Button(T("修正")) { mk.autoTrace = true; mk.tool = .trace; mk.selected = i; mk.autoEdit = i }
                    .fixedSize().help(T("在線不對的地方點一下，線就改成經過那裡（也可以直接拖線上的小圓點）"))
            }
        }
        colorDots(current: m.c ?? "auto", allowAuto: true) { c in
            mk.marks[i].c = c == "auto" ? nil : c
            mk.save(store)
        }
        Menu {
            Section(T("粗細")) {
                Button { mk.marks[i].lw = nil; mk.save(store) } label: { check(T("跟著全部"), m.lw == nil) }
                if let r = Optional(MarkStyle.rel(m.lw, base: mk.defaultWeight, MarkStyle.lwLevels)), r != 0 {
                    Text(MarkStyle.stepName(r, weight: true))
                }
                ForEach(MarkStyle.weights, id: \.0) { id, name in
                    let target = MarkStyle.lwLevels[id] ?? 1, overall = MarkStyle.lwLevels[mk.defaultWeight] ?? 1
                    let cur = overall + MarkStyle.rel(m.lw, base: mk.defaultWeight, MarkStyle.lwLevels)
                    Button { mk.marks[i].lw = MarkStyle.relText(target - overall); mk.save(store) } label: { check(name, m.lw != nil && cur == target) }
                }
            }
            Section(T("大小")) {
                Button { mk.marks[i].sz = nil; mk.save(store) } label: { check(T("跟著全部"), m.sz == nil) }
                if let r = Optional(MarkStyle.rel(m.sz, base: mk.defaultSize, MarkStyle.szLevels)), r != 0 {
                    Text(MarkStyle.stepName(r, weight: false))
                }
                ForEach(MarkStyle.sizes, id: \.0) { id, name in
                    let target = MarkStyle.szLevels[id] ?? 1, overall = MarkStyle.szLevels[mk.defaultSize] ?? 1
                    let cur = overall + MarkStyle.rel(m.sz, base: mk.defaultSize, MarkStyle.szLevels)
                    Button { mk.marks[i].sz = MarkStyle.relText(target - overall); mk.save(store) } label: { check(name, m.sz != nil && cur == target) }
                }
            }
            if m.isAuto {
                Button(T("改成手動調整（每個點都能拖）")) { mk.autoEdit = nil; mk.marks[i].k = nil; mk.marks[i].e = nil; mk.save(store) }
            }
        } label: { Image(systemName: "lineweight") }
            .menuStyle(.borderlessButton).fixedSize()
            .help(T("這一個的粗細、大小（平常跟著全部；「全部」在沒選標註時設定）"))
        Spacer(minLength: 0)
        Button(role: .destructive) { mk.remove(store) } label: { Image(systemName: "trash") }
            .buttonStyle(.borderless).help(T("刪掉這個標註（Delete）"))
    }

    @ViewBuilder private func check(_ title: String, _ on: Bool) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }

    /// 全部標註的粗細、大小：各三檔
    private func styleSegments(weight: String, size: String, setWeight: @escaping (String) -> Void,
                               setSize: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(get: { weight }, set: setWeight)) {
                ForEach(MarkStyle.weights, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().help(T("粗細：細 0.6、中 1、粗 1.5 pt"))
            Picker("", selection: Binding(get: { size }, set: setSize)) {
                ForEach(MarkStyle.shortSizes, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().help(T("標註符號和文字的大小"))
        }
    }

    private func placeholder(_ m: PhotoMark) -> String {
        switch m.t {
        case "point": T("編號（空白時自動）")
        case "measure": T("長度（空白時自動）")
        case "arrow": T("物相、裂紋…")
        case "box": T("例如 Fig. 3b")
        case "ellipse": T("例如 Initiation site")
        default: T("文字")
        }
    }

    private func colorDots(current: String, allowAuto: Bool, set: @escaping (String) -> Void) -> some View {
        HStack(spacing: 5) {
            if allowAuto {
                Button { set("auto") } label: {
                    Circle().fill(LinearGradient(colors: [.white, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5)).padding(2)
                        .overlay(Circle().stroke(current == "auto" ? Theme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).help(mk.selected == nil ? T("自動：看照片亮暗選白或黑") : T("跟著全部"))
            }
            ForEach(MarkColor.all, id: \.0) { id, name, c in
                Button { set(id) } label: {
                    Circle().fill(c).frame(width: 13, height: 13)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5)).padding(2)
                        .overlay(Circle().stroke(current == id ? Theme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).help(name + (id == "red" ? T("（深色底上不顯眼，色盲也不易分辨，少用）") : ""))
            }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}


/// 設定面板的「標註」。線掃：這張的掃描線粗細。
/// 拼版：沒選＝照多數的圖；和拼版不一樣的圖列出來，各自選「跟著拼版」「維持原本」，或把原圖也改成一樣
struct MarkStyleRow: View {
    let title: String
    let weightOnly: Bool
    @EnvironmentObject var store: Store

    private func val(_ k: String) -> String { store.doc?.options[k]?.string ?? "" }

    /// 線掃（和其他單張圖）：自己的粗細
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker("", selection: Binding(get: { val("mark_lw").isEmpty ? "normal" : val("mark_lw") },
                                          set: { store.setOption("mark_lw", $0 == "normal" ? .null : .string($0)) })) {
                ForEach(MarkStyle.weights, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }
}

/// 拼版的「統一」：圖表的座標軸對齊（只有開關）；照片的標註、比例尺照多數的圖（可以自己選），
/// 和拼版不一樣的照片列在一起，每張可以選跟著拼版、維持原本，或把原圖也改成一樣。
/// 座標軸對齊沒有「原本」可以維持（只是拼版裡怎麼排），所以不用一張一張設；標註、比例尺是每張圖自己的設定，才需要。
struct UnifyBlock: View {
    @EnvironmentObject var store: Store
    @State private var info: Store.PhotoUnifyInfo?
    @State private var charts = 0

    private static let positions = [("lower right", T("右下")), ("lower left", T("左下")), ("upper right", T("右上")), ("upper left", T("左上"))]
    private func val(_ k: String) -> JSONValue { store.doc?.options[k] ?? .null }
    private func on(_ k: String) -> Bool { val(k) != .bool(false) }
    /// 拼版這幾個設定的內容（清單也算），變了就重算
    private var signature: String {
        let keys = ["mark_lw", "mark_size", "mark_keep", "align_charts", "sb_match"] + Store.barKeys.map(\.0)
        let o = store.doc?.options ?? [:]
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        return keys.map { k in (try? enc.encode(o[k] ?? .null)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }.joined(separator: "|")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if charts >= 2 {
                Toggle(isOn: Binding(get: { on("align_charts") }, set: { store.setOption("align_charts", $0 ? .null : .bool(false)) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T("座標軸對齊"))
                        Text(T("對齊各張圖表的座標軸和軸標題")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let i = info, !i.panels.isEmpty, store.multiPhotoCount() >= 2 {
                if charts >= 2 { Divider() }
                if i.panels.contains(where: \.hasMarks) { marksRow(i) }
                if i.panels.contains(where: \.hasBar) { barRows(i) }
                let diff = i.panels.filter { i.marksDiffer($0) || i.barDiffers($0) }
                Text(i.marksAuto && i.barAuto ? T("依多數照片自動設定") : T("已自訂，↺ 可改回自動"))
                    .font(.caption).foregroundStyle(.tertiary)
                if !diff.isEmpty {
                    Text(T("和拼版不同的照片")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(diff, id: \.ref) { card($0, i) }
                }
            }
        }
        .task(id: store.panelRefs().joined(separator: ",") + "|\(store.docSerial)|" + signature + "|\(store.markRefresh)") {
            info = store.photoUnifyInfo()
            charts = store.multiChartCount()
        }
    }

    /// 「標題　↺ 選項」一行；放不下時選項換到第二行
    private func marksRow(_ i: Store.PhotoUnifyInfo) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(T("標註")).fixedSize(); Spacer(); marksPickers(i) }
            VStack(alignment: .leading, spacing: 6) { Text(T("標註")); HStack { Spacer(minLength: 0); marksPickers(i) } }
        }
    }

    @ViewBuilder private func marksPickers(_ i: Store.PhotoUnifyInfo) -> some View {
        Group {
            if !i.marksAuto {
                Button { store.setOptions(["mark_lw": .null, "mark_size": .null]) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("標註改回自動（照多數的照片）"))
            }
            Picker("", selection: Binding(get: { i.lw }, set: { store.setOption("mark_lw", .string($0)) })) {
                ForEach(MarkStyle.weights, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Picker("", selection: Binding(get: { i.size }, set: { store.setOption("mark_size", .string($0)) })) {
                ForEach(MarkStyle.shortSizes, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    @ViewBuilder private func barRows(_ i: Store.PhotoUnifyInfo) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(T("比例尺")).fixedSize(); Spacer(); barPickers(i) }
            VStack(alignment: .leading, spacing: 6) { Text(T("比例尺")); HStack { Spacer(minLength: 0); barPickers(i) } }
        }
        Toggle(isOn: Binding(get: { on("sb_match") }, set: { store.setOption("sb_match", $0 ? .null : .bool(false)) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(T("同倍率同長度"))
                Text(T("倍率相同的照片使用同樣的比例尺")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func barPickers(_ i: Store.PhotoUnifyInfo) -> some View {
        Group {
            if !i.barAuto {
                Button { store.setOptions(Dictionary(uniqueKeysWithValues: Store.barKeys.map { ($0.0, JSONValue.null) })) } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("比例尺改回自動（照多數的照片）"))
            }
            Picker("", selection: Binding(get: { i.bar["sb_style"]?.string ?? "classic" }, set: { store.setOption("sb_style", .string($0)) })) {
                ForEach(store.optionChoices("sb_style"), id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
            }
            .labelsHidden().fixedSize()
            Picker("", selection: Binding(get: { i.bar["sb_pos"]?.string ?? "lower right" }, set: { store.setOption("sb_pos", .string($0)) })) {
                ForEach(Self.positions, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden().fixedSize()
        }
    }

    private func describe(_ p: Store.PanelPhoto, _ i: Store.PhotoUnifyInfo) -> String {
        var parts: [String] = []
        if i.marksDiffer(p) { parts.append(T("標註：線\(MarkStyle.name(p.lw, MarkStyle.weights))、字\(MarkStyle.name(p.size, MarkStyle.sizes))")) }
        if i.barDiffers(p) {
            var b: [String] = []
            if p.bar["sb_style"] != i.bar["sb_style"] {
                let c = store.optionChoices("sb_style").first { $0.first == p.bar["sb_style"]?.string }
                b.append(c.map { $0.count > 1 ? $0[1] : $0[0] } ?? "")
            }
            if p.bar["sb_pos"] != i.bar["sb_pos"] { b.append(Self.positions.first { $0.0 == p.bar["sb_pos"]?.string }?.1 ?? "") }
            if p.bar["sb_label"] != i.bar["sb_label"] { b.append(p.bar["sb_label"] == .bool(false) ? T("不寫數字") : T("寫數字")) }
            if p.bar["sb_box"] != i.bar["sb_box"] { b.append(p.bar["sb_box"] == .bool(true) ? T("加底框") : T("不加底框")) }
            if p.bar["sb_color"] != i.bar["sb_color"] { b.append(T("顏色不同")) }
            parts.append(T("比例尺：\(b.filter { !$0.isEmpty }.joined(separator: L10n.comma))"))
        }
        return T("原本 \(parts.joined(separator: L10n.semicolon))")
    }

    private func card(_ p: Store.PanelPhoto, _ i: Store.PhotoUnifyInfo) -> some View {
        let keep = i.keep.contains(p.ref)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(p.letter).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(p.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            Text(describe(p, i)).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Picker("", selection: Binding(get: { keep ? "keep" : "follow" }, set: { v in store.setMarkKeep(p.ref, v == "keep") })) {
                    Text(T("跟著拼版")).tag("follow")
                    Text(T("維持原本")).tag("keep")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
                Button(T("原圖也改成一樣")) { store.matchFigurePhoto(p, i) }
                    .controlSize(.small)
                    .help(T("把原圖的標註和比例尺也改成和拼版一樣"))
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}
