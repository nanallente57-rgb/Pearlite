// 識圖（內建）：用 macOS 自己的文件辨識讀圖片裡的表格。離線、不用另外安裝，也不會讓 Pearlite 變大。
// 系統認表格的列、欄很準；它的弱點另外補：
// ・單獨一個數字常常漏掉 → 有墨的空格切出來，同一張小圖並排三次再讀一遍
// ・± 認成 ÷、+；英文字母認成長得一樣的俄文字母；Al 認成 AI → 照表格裡的寫法改回來
import CoreGraphics
import Foundation
import ImageIO
import Vision

enum TableOCR {
    static func rows(of url: URL) async throws -> [[String]] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
        // 小字放大再讀。英文數字、自動判斷語言各讀一次：有中文的格子用後者，其他用前者；兩次不一樣的格子再單獨看
        let plain = (Ink(raw)?.paper ?? 255) < 110 ? inverted(raw) : raw              // 深色畫面反過來，系統對白底黑字最準
        var im = max(plain.width, plain.height) < 1500 ? scaled(plain, 2) : plain
        func read(_ mode: String, _ im: CGImage) async throws -> Grid? {
            var req = RecognizeDocumentsRequest()
            req.textRecognitionOptions.automaticallyDetectLanguage = mode == "auto"
            if mode != "auto" { req.textRecognitionOptions.recognitionLanguages = mode == "han" ? hanFirst : languages }
            req.textRecognitionOptions.useLanguageCorrection = mode != "en"         // 只有中文用詞庫修正；數字、樣品名照原樣
            return grid(try await req.perform(on: im))
        }
        var auto = try await read("auto", im)
        if im !== plain, let a = auto, let h = a.lineHeight(Ink(im)), h < 26 {       // 字真的很小（一倍螢幕的截圖）：放得更大
            im = scaled(plain, min(5, 2 * 34 / h)); auto = try await read("auto", im) ?? auto
        }
        let latin = try await read("en", im)
        // 系統自動判斷語言時，只有一兩個中文欄名的表常被當成英文：用中文優先再讀一次，連續兩個以上中文字的格子才採用
        if var a = auto, !a.cells.joined().contains(where: { $0.contains(where: isHan) }), let h = try await read("han", im), h.sameShape(as: a) {
            for r in a.cells.indices { for c in a.cells[r].indices where h.cells[r][c].filter(isHan).count > 1 { a.cells[r][c] = h.cells[r][c] } }
            auto = a
        }
        guard var g = auto ?? latin, (g.cells.first?.count ?? 0) > 1 else {
            if let g = await inkRows(im) { return tidy(g) }                           // 小表格、整張都是一位數：自己照筆畫的位置切格子
            return try await looseRows(im)
        }
        let b2 = latin?.sameShape(as: g) == true ? latin : nil
        let hasHan = g.cells.joined().contains { $0.contains(where: isHan) }
        let small = hasHan && im !== plain ? try await read("auto", plain) : nil
        let z = small?.sameShape(as: g) == true ? small : nil
        let ink = Ink(im)
        let rects = g.rects()
        let nr = g.cells.count, nc = g.cells[0].count
        func cell(_ x: Grid?, _ r: Int, _ c: Int) -> String { fix(x?.cells[r][c] ?? "") }
        let boxes = (0..<nr).map { r in (0..<nc).map { c in g.owner[r][c] ? ink?.tight(rects[r][c]) : nil } }

        // 哪幾欄是數字、數字有多高多寬：之後用來判斷讀得合不合理
        let numeric = (0..<nc).map { c -> Bool in
            let v = (min(1, nr - 1)..<nr).map { cell(g, $0, c) }.filter { !$0.isEmpty }
            return !v.isEmpty && v.filter { isNumber($0) || $0.filter(\.isNumber).count * 2 > $0.count }.count * 10 >= v.count * 6
        }
        var heights: [CGFloat] = [], units: [CGFloat] = []
        for r in 0..<nr { for c in 0..<nc {
            guard let b = boxes[r][c] else { continue }
            let t = cell(g, r, c)
            if isNumber(t) { heights.append(b.height); if t.count >= 3, t == cell(b2, r, c) { units.append((b.width - 6) / digitsWide(t)) } }
        } }
        heights.sort(); units.sort()
        let digitH = heights.isEmpty ? 0 : heights[heights.count / 2], unit = units.isEmpty ? 0 : units[units.count / 2]
        /// 讀到的字和實際寬度差幾個數字
        func off(_ t: String, _ b: CGRect) -> CGFloat { unit > 0 && isNumber(t) ? abs((b.width - 6) / unit - digitsWide(t)) : 0 }

        /// 有沒有小數點和筆畫對不上
        func dotWrong(_ t: String, _ b: CGRect) -> Bool {
            // 只相信「看到一個分開的小數點，卻沒讀到」；小數點常和旁邊的字連在一起，看不到不代表沒有
            guard isNumber(t), !t.contains("±"), !t.contains("e"), !t.contains("."), let m = ink?.marks(b) else { return false }
            return m.count == t.count + 1 && m.dots.count == 1
        }
        var found = Set<[Int]>()                                                     // 系統沒給字、自己補讀到的格子
        // 可疑的格子先一起讀好（同時進行，比一格一格讀快很多）
        func suspicious(_ r: Int, _ c: Int, _ box: CGRect) -> Bool {
            let t = cell(g, r, c), other = b2 == nil ? t : cell(b2, r, c), wantNumber = numeric[c] && r > 0
            if t.contains(where: isHan) { return false }
            if !t.isEmpty && canon(t) == canon(other) && !odd(t) && (!wantNumber || isNumber(t)) && off(t, box) < 0.75 && !t.contains(",") && !(wantNumber && dotWrong(t, box)) { return false }
            return wantNumber || t.isEmpty || max(t.count, other.count) <= 12 || odd(other)
        }
        let picture = im, useHan = z != nil
        var early: [[Int]: [String]] = [:]
        await withTaskGroup(of: ([Int], [String]).self) { group in
            for r in 0..<nr { for c in 0..<nc {
                guard let box = boxes[r][c], suspicious(r, c, box) else { continue }
                let more = useHan && (odd(cell(g, r, c)) || cell(g, r, c).isEmpty)
                group.addTask {
                    var v = await readings(picture, box, han: false)
                    if more { v += await readings(picture, box, han: true) }
                    return ([r, c], v)
                }
            } }
            for await (k, v) in group { early[k] = v }
        }
        for r in 0..<nr {
            for c in 0..<nc where g.owner[r][c] {
                let t = cell(g, r, c), other = b2 == nil ? t : cell(b2, r, c)
                guard let box = boxes[r][c] else { g.cells[r][c] = t.isEmpty ? other : t; continue }
                let wantNumber = numeric[c] && r > 0
                if t.contains(where: isHan) {
                    if let o = z.map({ cell($0, r, c) }), canon(o) != canon(t) || odd(t) {
                        let again = await readings(im, box, han: true)
                        if again.contains(where: { canon($0) == canon(o) }) { g.cells[r][c] = o }
                    }
                    continue
                }
                if c > 0, found.contains([r, c - 1]), g.cells[r][c - 1].count > 1, t.hasPrefix(g.cells[r][c - 1] + " ") {       // 前一格的字被黏到這一格：拿掉
                    g.cells[r][c] = String(t.dropFirst(g.cells[r][c - 1].count)).trimmingCharacters(in: .whitespaces); continue
                }
                // y1 和 Y1：小寫 y 往下突出，比純數字高
                if digitH > 0, let name = [t, other].map(canon).first(where: { $0.range(of: #"^[yY]\d*$"#, options: .regularExpression) != nil }) {
                    g.cells[r][c] = (box.height > digitH * 1.12 ? "y" : "Y") + name.dropFirst(); continue
                }
                let fine = !t.isEmpty && canon(t) == canon(other) && !odd(t) && (!wantNumber || isNumber(t)) && off(t, box) < 0.75 && !t.contains(",") && !(wantNumber && dotWrong(t, box))
                if fine { g.cells[r][c] = other; continue }
                if !wantNumber, !t.isEmpty, max(t.count, other.count) > 12, !odd(other) { g.cells[r][c] = other.isEmpty ? t : other; continue }

                // 可疑的格子：多讀幾種，選最合理的
                var pool = [t, other].filter { !$0.isEmpty }
                if let v = early[[r, c]] { pool += v } else { pool += await readings(im, box, han: false) }
                if wantNumber { pool = pool.map { asNumber($0, narrow: box.width < box.height * 0.95) } }
                if digitH > 0, box.height < digitH + max(2, digitH * 0.07) {                        // 逗號會往下突出；沒有突出的是小數點
                    pool = pool.map { $0.replacingOccurrences(of: #"(?<=\d),(?=\d)"#, with: ".", options: .regularExpression) }
                }
                if wantNumber, let m = ink?.marks(box) {
                    for v in pool {
                        pool += v.range(of: #"^[-−]?\d+-\d+$"#, options: .regularExpression) != nil && (ink?.marks(box).dots.isEmpty == false || v.range(of: #"-\d{3,}$"#, options: .regularExpression) != nil) ? [(v.hasPrefix("-") ? "-" : "") + v.drop { $0 == "-" }.replacingOccurrences(of: "-", with: ".")] : []       // 93-564
                        let d = v.filter { $0 != "." }                                         // 小數點漏掉或多出來的：照筆畫的位置放
                        if d.allSatisfy({ $0.isNumber || $0 == "-" }), m.dots.count <= 1, m.count == d.count + m.dots.count {
                            if let k = m.dots.first, k > 0, k < d.count { pool.append(String(d.prefix(k)) + "." + String(d.dropFirst(k))) }
                        }
                    }
                }
                func worth(_ v: String) -> CGFloat {
                    var k = CGFloat(min(3, pool.filter { canon($0) == canon(v) }.count))
                    if !odd(v) { k += 2 }
                    if wantNumber && isNumber(v) { k += 3 }
                    let d = off(v, box); k += d < 0.5 ? 2 : (d < 0.9 ? 1 : -1)
                    if wantNumber && v.contains(",") { k -= 1 }
                    if wantNumber && dotWrong(v, box) { k -= 4 }
                    return k
                }
                var best = ""
                for v in pool where best.isEmpty || worth(v) > worth(best) { best = v }
                if best.count == 1, let ch = best.first, "cosuvwxzCOSUVWXZ".contains(ch), digitH > 0 {
                    best = box.height < digitH * 0.86 ? best.lowercased() : best.uppercased()
                }
                if best == "6" || best == "9", let ink, box.width > 12, box.height > 16, box.width < box.height * 1.1 { best = ink.isNine(box) ? "9" : "6" }
                if t.isEmpty, other.isEmpty, !best.isEmpty { found.insert([r, c]) }
                g.cells[r][c] = best
            }
        }
        for c in 0..<nc where nr > 2 {
            let col = (1..<nr).map { fix(g.cells[$0][c]) }
            func hits(_ p: String) -> Int { col.filter { $0.range(of: p, options: .regularExpression) != nil }.count }
            if hits(#"^[-−]?\d[\d.]* ± \d"#) * 2 >= col.filter({ !$0.isEmpty }).count {        // 這一欄都是「數值 ± 誤差」
                for r in 1..<nr { g.cells[r][c] = fix(g.cells[r][c]).replacingOccurrences(of: #"^([-−]?\d+(?:\.\d+)?)\s*[^\d.\s]\s*(\d+(?:\.\d+)?)$"#, with: "$1 ± $2", options: .regularExpression) }
            }
            if !numeric[c], hits(#"^S\d$"#) > 0 { for r in 1..<nr where col[r - 1].range(of: #"^5\d$"#, options: .regularExpression) != nil { g.cells[r][c] = "S" + col[r - 1].dropFirst() } }
        }
        for c in 0..<nc where numeric[c] && nr > 1 {                                       // 0 開頭的整數（0187）：漏了小數點
            for r in 1..<nr { g.cells[r][c] = g.cells[r][c].replacingOccurrences(of: #"^([-−]?)0(\d+)$"#, with: "$1\u{200B}0.$2", options: .regularExpression).replacingOccurrences(of: "\u{200B}", with: "") }
        }
        // 逗號是小數點認錯的證據：後面不是剛好三位，或表裡有沒加逗號的四位整數 → 全部改成小數點
        let all = g.cells.joined().map(fix)
        if all.contains(where: { $0.range(of: #"^[-−]?\d+,(?:\d{1,2}|\d{4,})$"#, options: .regularExpression) != nil })
            || (all.contains { $0.contains(",") } && all.contains { $0.range(of: #"^\d{4,}(?:\.\d+)?$"#, options: .regularExpression) != nil }) {
            for r in g.cells.indices { for c in g.cells[r].indices where isNumber(fix(g.cells[r][c]).replacingOccurrences(of: ",", with: ".")) {
                g.cells[r][c] = fix(g.cells[r][c]).replacingOccurrences(of: ",", with: ".")
            } }
        }
        for r in g.cells.indices where g.cells[r].contains(where: { $0.count == 1 && $0 != $0.uppercased() }) {       // 「x、Y」→「x、y」
            for c in g.cells[r].indices where canon(g.cells[r][c]) == "Y" { g.cells[r][c] = "y" }
        }
        // 整欄（列）都沒讀到字：改用筆畫的位置切，讀到比較多就用它
        let full = g.cells.joined().filter { !$0.isEmpty }.count
        let holes = g.cells.contains { $0.allSatisfy(\.isEmpty) } || (g.cells.first?.indices ?? 0..<0).contains { c in g.cells.allSatisfy { $0[c].isEmpty } }
        if holes, let k = await inkRows(im), k.joined().filter({ !$0.isEmpty }).count > full { return tidy(k) }
        return tidy(g.cells)
    }

    /// 先讓系統把辨識模型準備好（每次更新 Pearlite 或系統後的第一次約要半分鐘）：開 App 時在背景做，真的要用時就不用等
    static func warm() async {
        guard let c = context(320, 120) else { return }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 320, height: 120))
        c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(x: 40, y: 40, width: 6, height: 40))
        guard let im = c.makeImage() else { return }
        _ = try? await RecognizeDocumentsRequest().perform(on: im)
        var t = RecognizeTextRequest(); t.recognitionLevel = .accurate
        _ = try? await t.perform(on: im)
    }

    private static func isHan(_ c: Character) -> Bool { c.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }

    private static func isNumber(_ s: String) -> Bool {
        s.range(of: #"^[<>≤≥~≈]?\s*[-+−]?\d{1,3}(?:,\d{3})+(?:\.\d+)?$|^[<>≤≥~≈]?\s*[-+−]?\d+(?:\.\d+)?(?:[eE][-+−]?\d+)?%?(?:\s*[±]\s*\d+(?:\.\d+)?)?$"#, options: .regularExpression) != nil
    }

    /// 數字欄裡認成字母的：1 認成 l、I，0 認成 O、°（並排好幾個時會讀到一串一樣的）
    private static func asNumber(_ s: String, narrow: Bool) -> String {
        guard !isNumber(s), let f = s.first else { return s }
        let same = s.allSatisfy { $0 == f }
        guard same && narrow || s.count == 1 else { return s }
        return "lLI|i!Ii".contains(f) ? "1" : ("oO°DQ".contains(f) ? "0" : (f.isNumber ? String(f) : s))
    }

    /// 不像表格裡會出現的字：€、†、ł 這種，多半是認錯
    private static func odd(_ s: String) -> Bool {
        s.unicodeScalars.contains { u in
            switch u.value {
            case 0x20...0x7E: return "|{}`@$".unicodeScalars.contains(u)
            case 0x391...0x3C9, 0x2070...0x209F, 0x3400...0x9FFF, 0x3000...0x303F, 0xFF00...0xFF60, 0x2010...0x2015, 0x2190...0x2193, 0x2260...0x2265: return false
            case 0xB0, 0xB1, 0xB2, 0xB3, 0xB5, 0xB7, 0xB9, 0xC5, 0xD7, 0x2032, 0x2033, 0x2103, 0x2212, 0x2248, 0x221A, 0x221E: return false
            default: return true
            }
        }
    }

    /// 這串數字排出來有幾個數字寬（大部分字型的數字都一樣寬，小數點大約一半）
    private static func digitsWide(_ s: String) -> CGFloat {
        s.reduce(0) { $0 + (".,: ".contains($1) ? 0.5 : "-−".contains($1) ? 0.65 : "±+<>=".contains($1) ? 1.05 : "%".contains($1) ? 1.6 : 1) }
    }

    static let languages = ["en-US"].map { Locale.Language(identifier: $0) }
    static let hanFirst = ["zh-Hant", "zh-Hans", "en-US"].map { Locale.Language(identifier: $0) }

    // ── 表格 ────────────────────────────────────────────────────────
    private struct Grid {
        var cells: [[String]]
        var owner: [[Bool]]                 // 合併儲存格只有左上角那一格有字
        var boxes: [[CGRect?]]              // 格子的位置（0–1，左上角為原點）
        var area: CGRect

        /// 純數字格子的字高（像素）
        func lineHeight(_ ink: Ink?) -> CGFloat? {
            let rs = rects()
            let v = cells.indices.flatMap { r in cells[r].indices.compactMap { c -> CGFloat? in
                cells[r][c].count > 1 && cells[r][c].allSatisfy { $0.isNumber || $0 == "." } ? ink?.tight(rs[r][c])?.height : nil
            } }.sorted()
            return v.isEmpty ? nil : v[v.count / 2] - 6
        }

        func sameShape(as o: Grid) -> Bool { cells.count == o.cells.count && cells.first?.count == o.cells.first?.count }

        /// 每一格的範圍：有字的格子系統會給，沒字的由同一列、同一欄推出來
        func rects() -> [[CGRect]] {
            func spans(_ n: Int, _ pick: (Int) -> [(CGFloat, CGFloat)], _ lo: CGFloat, _ hi: CGFloat) -> [(CGFloat, CGFloat)] {
                var s: [(CGFloat, CGFloat)?] = (0..<n).map { i in
                    let v = pick(i); return v.isEmpty ? nil : (v.map { $0.0 }.min()!, v.map { $0.1 }.max()!)
                }
                for i in 0..<n where s[i] == nil {                       // 整列（欄）都沒讀到：夾在前後中間
                    let p = s[..<i].compactMap { $0 }.last?.1 ?? lo, q = s[(i + 1)...].compactMap { $0 }.first?.0 ?? hi
                    s[i] = (p, max(p, q))
                }
                let t = s.map { $0! }
                return (0..<n).map { i in (i == 0 ? lo : (t[i - 1].1 + t[i].0) / 2, i == n - 1 ? hi : (t[i].1 + t[i + 1].0) / 2) }
            }
            let nr = cells.count, nc = cells.first?.count ?? 0
            let ys = spans(nr, { r in (0..<nc).compactMap { boxes[r][$0].map { ($0.minY, $0.maxY) } } }, area.minY, area.maxY)
            let xs = spans(nc, { c in (0..<nr).compactMap { boxes[$0][c].map { ($0.minX, $0.maxX) } } }, area.minX, area.maxX)
            return ys.map { y in xs.map { x in CGRect(x: x.0, y: y.0, width: max(0, x.1 - x.0), height: max(0, y.1 - y.0)) } }
        }
    }

    private static func grid(_ obs: [DocumentObservation]) -> Grid? {
        let tables = obs.flatMap { $0.document.tables }
        guard let t = tables.max(by: { $0.rows.joined().count < $1.rows.joined().count }) else { return nil }
        let cells = t.rows.joined()
        let nr = (cells.map { $0.rowRange.upperBound }.max() ?? -1) + 1, nc = (cells.map { $0.columnRange.upperBound }.max() ?? -1) + 1
        guard nr > 0, nc > 1 || nr > 1 else { return nil }
        var g = Grid(cells: Array(repeating: Array(repeating: "", count: nc), count: nr), owner: Array(repeating: Array(repeating: true, count: nc), count: nr),
                     boxes: Array(repeating: Array(repeating: nil, count: nc), count: nr), area: .zero)
        var seen = Set<[Int]>()
        for c in cells {
            let r0 = c.rowRange.lowerBound, c0 = c.columnRange.lowerBound
            guard seen.insert([r0, c0]).inserted else { continue }
            for r in c.rowRange { for k in c.columnRange where r != r0 || k != c0 { g.owner[r][k] = false } }
            let s = c.content.text.transcript.replacingOccurrences(of: "\n", with: " ")
            g.cells[r0][c0] = s
            if !s.isEmpty, c.columnRange.count == 1, c.rowRange.count == 1 { g.boxes[r0][c0] = flip(c.content.text.boundingRegion.boundingBox.cgRect) }
        }
        let a = flip(t.boundingRegion.boundingBox.cgRect).insetBy(dx: -0.01, dy: -0.01)
        g.area = a.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return g
    }

    private static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }

    // ── 沒有認出表格（例如只有兩三行數字）：照文字的位置排成列、欄 ─────────────
    private static func looseRows(_ im: CGImage) async throws -> [[String]] {
        var req = RecognizeTextRequest()
        req.recognitionLevel = .accurate; req.usesLanguageCorrection = false; req.automaticallyDetectsLanguage = true
        var items = try await req.perform(on: im).compactMap { o -> (String, CGRect)? in
            o.topCandidates(1).first.map { ($0.string, flip(o.boundingBox.cgRect)) }
        }
        items.sort { $0.1.midY < $1.1.midY }
        var lines: [[(String, CGRect)]] = []
        for it in items {
            if let last = lines.last, let h = last.first, abs(h.1.midY - it.1.midY) < max(h.1.height, it.1.height) * 0.5 { lines[lines.count - 1].append(it) } else { lines.append([it]) }
        }
        let widest = lines.max { $0.count < $1.count } ?? []
        let anchors = widest.map { $0.1 }.sorted { $0.minX < $1.minX }
        guard anchors.count > 1 else { return tidy(lines.map { $0.sorted { $0.1.minX < $1.1.minX }.flatMap { $0.0.split(separator: " ").map(String.init) } }) }
        return tidy(lines.map { line in
            var row = Array(repeating: "", count: anchors.count)
            for it in line {
                let k = anchors.indices.min { abs(anchors[$0].midX - it.1.midX) < abs(anchors[$1].midX - it.1.midX) }!
                row[k] += (row[k].isEmpty ? "" : " ") + it.0
            }
            return row
        })
    }

    /// 照筆畫的位置切格子：橫的空白分列、直的空白（或格線）分欄，每一格單獨讀
    private static func inkRows(_ im: CGImage) async -> [[String]]? {
        guard let ink = Ink(im) else { return nil }
        let (rows, cols) = ink.bands()
        guard rows.count > 1, cols.count > 1, rows.count * cols.count <= 240 else { return nil }
        var out: [[String]] = []
        for y in rows {
            var line: [String] = []
            for x in cols {
                let unit = CGRect(x: CGFloat(x.lowerBound) / CGFloat(ink.w), y: CGFloat(y.lowerBound) / CGFloat(ink.h),
                                  width: CGFloat(x.count) / CGFloat(ink.w), height: CGFloat(y.count) / CGFloat(ink.h))
                guard let box = ink.tight(unit, inset: false) else { line.append(""); continue }
                line.append(await readCell(im, box))
            }
            out.append(line)
        }
        return out.joined().filter { !$0.isEmpty }.count * 2 >= rows.count * cols.count ? out : nil
    }

    // ── 單獨讀一格 ────────────────────────────────────────────────────
    /// 幾種讀法的結果（最可能的在前）。系統會略過孤單的一個字，同一塊並排三次就讀得到
    private static func readings(_ im: CGImage, _ box: CGRect, han: Bool) async -> [String] {
        let px = box.integral
        guard px.width >= 2, px.height >= 4, let crop = im.cropping(to: px) else { return [] }
        let paper = background(crop)
        func look(_ times: Int, _ height: CGFloat) async -> [String] {
            let k = height / px.height, w = px.width * k, h = height, gap = w > h * 2.5 ? h * 2.5 : h * 0.55, pad = h * 0.8
            let W = Int(CGFloat(times) * w + CGFloat(times - 1) * gap + 2 * pad), H = Int(h + 2 * pad)
            guard let c = context(W, H) else { return [] }
            c.setFillColor(paper); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            c.interpolationQuality = .high
            for i in 0..<times { c.draw(crop, in: CGRect(x: pad + CGFloat(i) * (w + gap), y: pad, width: w, height: h)) }
            guard let pic = c.makeImage() else { return [] }
            var req = RecognizeTextRequest()
            req.recognitionLevel = .accurate; req.usesLanguageCorrection = han
            req.recognitionLanguages = han ? hanFirst : languages
            let obs = ((try? await req.perform(on: pic)) ?? []).sorted { $0.boundingBox.cgRect.minX < $1.boundingBox.cgRect.minX }
            if times == 1 {
                guard obs.count == 1 else { return obs.isEmpty ? [] : [obs.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")] }
                return obs[0].topCandidates(4).map(\.string)
            }
            let words = obs.compactMap { $0.topCandidates(1).first?.string }
            if words.count == times { return words }                                         // 各自讀成一句
            let all = Array(words.joined().filter { !$0.isWhitespace })
            if !all.isEmpty, all.count % times == 0 { return all.chunks(all.count / times).map { String($0) } }
            return words.flatMap { $0.split(separator: " ").map(String.init) }
        }
        var out = await look(3, 44)
        out += await look(1, 64)
        if px.width < px.height * 1.6 { out += await look(5, 36) } else { out += await look(1, 36) }       // 一兩個字的再多排幾次
        if out.isEmpty { out = await look(4, 58) }
        if out.isEmpty { out = await look(2, 30) }
        return out.map(fix).filter { !$0.isEmpty }
    }

    private static func readCell(_ im: CGImage, _ box: CGRect) async -> String {
        let v = await readings(im, box, han: false)
        return v.max { a, b in v.filter { $0 == a }.count < v.filter { $0 == b }.count } ?? ""
    }

    private static func background(_ im: CGImage) -> CGColor {
        guard let i = Ink(im) else { return CGColor(gray: 1, alpha: 1) }
        return CGColor(gray: CGFloat(i.paper) / 255, alpha: 1)
    }

    /// 灰階畫面：看一格裡有沒有字、字在哪裡（格線不算）
    private final class Ink {
        let w: Int, h: Int, px: [UInt8], paper: UInt8
        init?(_ im: CGImage) {
            w = im.width; h = im.height
            var buf = [UInt8](repeating: 0, count: im.width * im.height)
            let ok = buf.withUnsafeMutableBytes { p -> Bool in
                guard let c = CGContext(data: p.baseAddress, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return true
            }
            guard ok else { return nil }
            px = buf
            var hist = [Int](repeating: 0, count: 256)
            for v in buf { hist[Int(v)] += 1 }
            paper = UInt8(hist.indices.max { hist[$0] < hist[$1] } ?? 255)
        }

        /// 有字的橫帶、直帶（像素）；超過六成都是墨的整行整列是格線，當分隔
        func bands() -> ([Range<Int>], [Range<Int>]) {
            func dark(_ x: Int, _ y: Int) -> Bool { abs(Int(px[y * w + x]) - Int(paper)) > 45 }
            let yn = (0..<h).map { y in (0..<w).reduce(0) { $0 + (dark($1, y) ? 1 : 0) } }, xn = (0..<w).map { x in (0..<h).reduce(0) { $0 + (dark(x, $1) ? 1 : 0) } }
            let yLine = yn.map { $0 > w * 6 / 10 }, xLine = xn.map { $0 > h * 6 / 10 }
            let nx = xLine.filter { $0 }.count, ny = yLine.filter { $0 }.count
            func runs(_ on: [Bool], _ line: [Bool], _ gap: Int) -> [Range<Int>] {
                var out: [Range<Int>] = [], start: Int?, last = 0
                for i in on.indices {
                    if line[i] { if let s = start { out.append(s..<(last + 1)); start = nil }; continue }
                    guard on[i] else { continue }
                    if let s = start, i - last > gap { out.append(s..<(last + 1)); start = i } else if start == nil { start = i }
                    last = i
                }
                if let s = start { out.append(s..<(last + 1)) }
                return out
            }
            let rows = runs(yn.map { $0 > nx }, yLine, 2).filter { $0.count >= 7 }
            guard !rows.isEmpty else { return ([], []) }
            let mid = rows.map(\.count).sorted()[rows.count / 2]
            let cols = runs(xn.map { $0 > ny }, xLine, mid).filter { $0.count >= 2 }
            return (rows.map { max(0, $0.lowerBound - 2)..<min(h, $0.upperBound + 2) }, cols.map { max(0, $0.lowerBound - 2)..<min(w, $0.upperBound + 2) })
        }

        /// 一格裡的筆畫一個一個看：哪幾個是小數點（矮、貼著底）；全部有幾個
        func marks(_ box: CGRect) -> (count: Int, dots: [Int]) {
            let x0 = Int(box.minX), x1 = min(w, Int(box.maxX)), y0 = Int(box.minY), y1 = min(h, Int(box.maxY))
            var hist = [Int](repeating: 0, count: 256)
            for y in y0..<y1 { for x in x0..<x1 { hist[Int(px[y * w + x])] += 1 } }
            let bg = hist.indices.max { hist[$0] < hist[$1] } ?? Int(paper)
            func dark(_ x: Int, _ y: Int) -> Bool { abs(Int(px[y * w + x]) - bg) > 70 }
            var parts: [(Int, Int)] = [], lo = Int.max, hi = -1                       // 每一段筆畫的上下緣
            for x in x0..<x1 {
                let ys = (y0..<y1).filter { dark(x, $0) }
                if let a = ys.first, let b = ys.last { lo = min(lo, a); hi = max(hi, b) } else if hi >= 0 { parts.append((lo, hi)); lo = .max; hi = -1 }
            }
            if hi >= 0 { parts.append((lo, hi)) }
            let top = parts.map(\.0).min() ?? 0, bottom = parts.map(\.1).max() ?? 0, H = bottom - top + 1
            return (parts.count, parts.indices.filter { parts[$0].1 - parts[$0].0 + 1 <= H * 3 / 10 && parts[$0].0 > top + H * 6 / 10 })
        }

        /// 6 和 9：6 的右上是空的、9 的左下是空的
        func isNine(_ box: CGRect) -> Bool {
            let x0 = Int(box.minX) + 3, x1 = min(w, Int(box.maxX) - 3), y0 = Int(box.minY) + 3, y1 = min(h, Int(box.maxY) - 3)
            let bg = Int(px[max(0, y0 - 3) * w + max(0, x0 - 3)]), W = x1 - x0, H = y1 - y0
            func n(_ xs: Range<Int>, _ ys: Range<Int>) -> Int { ys.reduce(0) { t, y in t + xs.reduce(0) { $0 + (abs(Int(px[y * w + $1]) - bg) > 70 ? 1 : 0) } } }
            return n(x0 + W * 2 / 3..<x1, y0 + H * 25 / 100..<y0 + H * 42 / 100) > n(x0..<x0 + W / 3, y0 + H * 58 / 100..<y0 + H * 75 / 100)
        }

        func tight(_ unit: CGRect, inset: Bool = true) -> CGRect? {
            let dx = inset ? unit.width * 0.04 : 0, dy = inset ? unit.height * 0.06 : 0
            let x0 = max(0, Int((unit.minX + dx) * CGFloat(w))), x1 = min(w, Int((unit.maxX - dx) * CGFloat(w)))
            let y0 = max(0, Int((unit.minY + dy) * CGFloat(h))), y1 = min(h, Int((unit.maxY - dy) * CGFloat(h)))
            guard x1 - x0 > 3, y1 - y0 > 5 else { return nil }
            var hist = [Int](repeating: 0, count: 256)                                  // 這一格自己的底色（斑馬紋、灰底）
            for y in y0..<y1 { for x in x0..<x1 { hist[Int(px[y * w + x])] += 1 } }
            let bg = hist.indices.max { hist[$0] < hist[$1] } ?? Int(paper)
            func dark(_ x: Int, _ y: Int) -> Bool { abs(Int(px[y * w + x]) - bg) > 70 }
            let rows = (y0..<y1).filter { y in let n = (x0..<x1).filter { dark($0, y) }.count; return n > 0 && n < (x1 - x0) * 9 / 10 }
            let cols = (x0..<x1).filter { x in let n = (y0..<y1).filter { dark(x, $0) }.count; return n > 0 && n < (y1 - y0) * 9 / 10 }
            guard let a = rows.first, let b = rows.last, var l = cols.first, var r = cols.last, b - a >= 5, r - l >= 1 else { return nil }
            if inset {
                // 字超出系統給的邊界（常常切掉第一個數字）：和格子裡的筆畫相連的也算進來，隔超過一個空格就停
                let gap = max(2, (b - a) * 35 / 100)
                func inked(_ x: Int) -> Bool { let n = (a...b).filter { dark(x, $0) }.count; return n > 0 && n < (b - a + 1) * 98 / 100 }
                var x = l - 1
                while x >= max(0, l - gap) { if inked(x) { l = x }; x -= 1 }
                x = r + 1
                while x < min(w, r + gap + 1) { if inked(x) { r = x }; x += 1 }
            }
            return CGRect(x: l - 3, y: a - 3, width: r - l + 7, height: b - a + 7).intersection(CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    private static func inverted(_ im: CGImage) -> CGImage {
        guard let c = context(im.width, im.height) else { return im }
        let r = CGRect(x: 0, y: 0, width: im.width, height: im.height)
        c.draw(im, in: r)
        c.setBlendMode(.difference); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r)
        return c.makeImage() ?? im
    }

    private static func scaled(_ im: CGImage, _ k: CGFloat) -> CGImage {
        let w = Int(CGFloat(im.width) * k), h = Int(CGFloat(im.height) * k)
        guard let c = context(w, h) else { return im }
        c.interpolationQuality = .high
        c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage() ?? im
    }

    // ── 常見的誤認 ────────────────────────────────────────────────────
    /// 長得一樣的俄文、希臘字母 → 英文字母（論文表格裡幾乎不會有俄文）
    private static let lookalike: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(
        "АВСЕНІЈКМОРЅТХУЗабвсеһіјкморѕтхуз", "ABCEHIJKMOPSTXY3a6ʙcehijkmopstxy3").map { ($0, $1) })

    private static func canon(_ s: String) -> String { String(fix(s).filter { !$0.isWhitespace }).replacingOccurrences(of: "−", with: "-") }

    static func fix(_ s: String) -> String {
        var t = String(s.map { lookalike[$0] ?? $0 }).trimmingCharacters(in: .whitespacesAndNewlines)
        func sub(_ p: String, _ r: String) { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        sub(#"(?<=\d)[•·](?=\d)"#, ".")
        sub(#"(?<=\d)[€ęëéê](?=[-−+]?\d)"#, "e"); sub(#"^(\d\.\d+)[0oO©]([-−]\d{1,2})$"#, "$1e$2")                                         // 科學記號 1.2e-5
        sub(#"^([-+−]?\d+(?:\.\d+)?)\s*[÷+=‡†±土士$]\s*(\d+(?:\.\d+)?)$"#, "$1 ± $2")       // 數值 ± 誤差
        sub(#"[(（]\s*(?:[ルµμцų1|]|(?![mncdkpf])[A-Za-z])m\s*[)）]"#, "(μm)")
        sub(#"°\s*[CСс]\b"#, "°C")
        sub(#"cm['’´]"#, "cm³")
        sub(#"^20(?=\s*[(（/]?\s*(?:°|deg))"#, "2θ")                                       // XRD 的 2θ
        sub(#"[（(]\s*(wt|at|mol|vol)\.?\s*[^)）\w]?[e4]?\s*[)）]"#, "($1%)"); sub(#"(?<=[)）])[.,·]$"#, ""); sub(#"[(（]H[YU][)）]"#, "(HV)")
        sub(#"[（(][名X#&][）)]"#, "(%)"); sub("品粒", "晶粒")
        sub(#"^([B-SU-Z])l$"#, "$1" + "1")                                                  // S1 認成 Sl（Al、Tl 是元素，不動）
        if t.lowercased() == "sic" { t = "SiC" }
        sub(#"^T[Il1i|][O0][2:zZ]$"#, "TiO2"); sub(#"^A[lI1][2zZ][O0]3$"#, "Al\u{200B}2O3"); t = t.replacingOccurrences(of: "\u{200B}", with: ""); sub(#"^AI(?=\s*[(（])"#, "Al"); sub("産", "產")
        if t.filter({ "(（".contains($0) }).count == t.filter({ ")）".contains($0) }).count + 1 { t += ")" }          // 右括號漏掉
        // 化學式：AI 是 Al（鋁），氧化物裡的 0 是 O
        sub(#"\bAI(?=[\d₀-₉N]|$)"#, "Al")
        sub(#"\bA[1l]2[0O]3(?![0-9A-Za-z.])"#, "Al\u{200B}2O3"); sub(#"\b(Al|Fe|Cr|Y|La|In|Ga|B|Nd|Sc|Bi)2[0O]3(?![0-9A-Za-z.])"#, "$1\u{200B}2O3"); t = t.replacingOccurrences(of: "\u{200B}", with: "")
        sub(#"\b(Ti|Si|Zr|Ce|Hf|Sn|Mn|Ru|Ir)02(?![0-9A-Za-z.])"#, "$1O2")
        if t.contains("AI"), t.range(of: #"^(?:(?:AI|[A-Z][a-z]?)[\d.₀-₉]*)+$"#, options: .regularExpression) != nil { t = t.replacingOccurrences(of: "AI", with: "Al") }
        return t
    }

    private static func tidy(_ rows: [[String]]) -> [[String]] { rows.map { $0.map(fix) }.filter { $0.contains { !$0.isEmpty } } }
}

private extension Array {
    func chunks(_ n: Int) -> [ArraySlice<Element>] { stride(from: 0, to: count, by: n).map { self[$0..<Swift.min($0 + n, count)] } }
}
