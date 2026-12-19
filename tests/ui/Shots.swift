// README 的截圖和動圖（tests/shots.sh）：用示範數據擺好幾個畫面存成圖，再錄一段「點軸標題、改字、圖跟著變」
import AppKit
import SwiftUI

extension View {
    /// 玻璃材質存不進圖片：測試版編譯前（ui.sh）把 glassEffect 換成這個實色卡片
    func solidGlass<S: Shape>(_ glass: Glass, in shape: S) -> some View {
        background { shape.fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(0.16), radius: 12, y: 4) }
            .overlay { shape.stroke(Color.black.opacity(0.08), lineWidth: 0.5) }
    }
}

extension UITest {
    static func grab(_ w: NSWindow, _ name: String) {
        guard let v = w.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        // 側邊欄在半透明材質裡，整塊存不進圖片：清單單獨畫一次，貼回原來的位置
        func all(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(all) }
        if let side = all(v).first(where: { $0.documentView is NSOutlineView || $0.documentView is NSTableView }), let list = side.documentView,
           let part = list.bitmapImageRepForCachingDisplay(in: list.visibleRect), let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            list.cacheDisplay(in: list.visibleRect, to: part)
            let f = list.convert(list.visibleRect, to: nil)                      // 視窗座標，左下角為原點
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
            NSColor(white: 0.975, alpha: 1).setFill()
            let hole = NSRect(x: 0, y: 0, width: f.maxX, height: v.bounds.height - 89)      // 搜尋框以下
            hole.clip(); hole.fill()
            part.draw(in: f, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    static func middle(_ id: String) -> CGPoint? {
        guard let h = store.hits.first(where: { $0.id == id }) else { return nil }
        return CGPoint(x: paper.minX + paper.width * (h.rect[0] + h.rect[2]) / 2, y: paper.minY + paper.height * (h.rect[1] + h.rect[3]) / 2)
    }

    /// 示範用的圖名照介面語言
    static func N(_ en: String, _ hant: String) -> String { L10n.lang == "en" ? en : L10n.lang == "zh-Hans" ? L10n.hans(hant) : hant }

    static func make(_ id: String, _ name: String, _ options: [String: JSONValue] = [:]) async {
        guard let s = store.specs.first(where: { $0.id == id }) else { return }
        store.newDoc(from: s); store.setName(name)
        if !options.isEmpty { store.setOptions(options) }
        await idle(); store.save(); await idle()
    }

    /// README 第一張動圖：儀器給的線掃檔＋照片 → 自動分區 → 對齊照片 → 組圖。素材在 <輸出>/scan（tests/scan_demo.sh 放的公開數據）
    static func scanDemo(_ w: NSWindow, _ dir: URL) async {
        func note(_ t: String) {
            let u = out.appendingPathComponent("scan-log.txt")
            try? (((try? String(contentsOf: u, encoding: .utf8)) ?? "") + t + "\n").write(to: u, atomically: true, encoding: .utf8)
        }
        func grab(_ w: NSWindow, _ name: String) { point(nil, false); RunLoop.main.run(until: Date().addingTimeInterval(0.05)); Self.grab(w, name) }      // 使用者的滑鼠剛好停在圖上也不要泛藍
        w.setFrame(NSRect(x: 40, y: 60, width: 1280, height: 800), display: true)
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
        guard let ls = store.specs.first(where: { $0.id == "linescan" }), let ph = store.specs.first(where: { $0.id == "photo" }),
              let mu = store.specs.first(where: { $0.id == "multi" }) else { return }
        store.newDoc(from: ls); store.setName(N("Line scan across a sub-element", "子單元截面的線掃"))
        for k in store.doc?.tables.keys.map({ $0 }) ?? [] { store.doc?.tables[k]?.rows = [] }
        store.doc?.tables["default:profile"]?.columns = ["x"]
        store.setOptions(["photo": .null, "scan": .null]); store.scheduleRender(immediate: true); await idle()
        // 1. 匯入 EDAX 的 .xls：元素、距離、單位自動整理；區域自動分
        offer(await store.readTable(file: dir.appendingPathComponent("scan.xls"))); await wait(1.2); grab(w, "scan-import")
        pressImport(); await idle(); await wait(1); await idle()
        store.setOption("hide_elems", .array(["C", "O", "Ga", "Al", "Si", "Au", "Pd"].map { .string($0) })); await idle(); await wait(0.6)
        store.toast = nil; await wait(0.4); grab(w, "scan-curves")
        // 2. 加照片：長度照比例設好；從中間拖到掃描的位置，靠近時吸到分層上
        store.addPhoto(dir.appendingPathComponent("photo.tif")); await idle(); await wait(1.2); store.toast = nil; await wait(0.4)
        guard let size = store.photoSize(), let from = store.scanGeom(),
              let t = try? JSONDecoder().decode([Double].self, from: Data(contentsOf: dir.appendingPathComponent("scan.json"))) else { note("沒有照片"); return }
        var to = from                                    // 真正掃描的位置（儀器截圖比對出來的），故意放偏一點，看吸附拉不拉得回來
        to.p0 = CGPoint(x: t[0] * size.width, y: t[1] * size.height); to.p1 = CGPoint(x: t[2] * size.width, y: t[3] * size.height)
        note("長度 \(from.length) 真正的 \(to.length)")
        let off = 7.0; var near = to; near.p0.x += to.u.dx * off; near.p0.y += to.u.dy * off; near.p1.x += to.u.dx * off; near.p1.y += to.u.dy * off
        let steps = 16
        for k in 0...steps {
            let f = CGFloat(k) / CGFloat(steps), e = f * f * (3 - 2 * f)
            var g = from
            g.p0 = CGPoint(x: from.p0.x + (near.p0.x - from.p0.x) * e, y: from.p0.y + (near.p0.y - from.p0.y) * e)
            g.p1 = CGPoint(x: from.p1.x + (near.p1.x - from.p1.x) * e, y: from.p1.y + (near.p1.y - from.p1.y) * e)
            store.setScan(store.locked(g), live: true); await wait(0.12)
            grab(w, String(format: "drag-%02d", k))
        }
        let s = snap(store.locked(near), 26)
        note("放的位置偏了 \(off) 像素；吸附後離真正的位置 \(s.map { String(format: "%.1f 像素", hypot($0.p0.x - to.p0.x, $0.p0.y - to.p0.y)) } ?? "（沒有吸附）")，1 像素＝0.108 µm")
        store.setScan(store.locked(s ?? to), exact: false); showSnapped(s != nil); await idle(); await wait(0.6); store.toast = nil; await wait(0.3)
        grab(w, "drag-snap")
        store.photoEditing = false; store.scheduleRender(immediate: true); await wait(0.6); await idle(); await wait(0.8); grab(w, "scan-aligned")
        // 3. 區域改成相的名稱，存檔；照片各一張（比例尺自動讀），拼成一張
        if var r = store.doc?.tables["default:regions"], let c = r.columns.firstIndex(of: "label") {
            for (i, n) in ["Cu", "Nb", "Nb$_{3}$Sn", "Cu"].enumerated() where r.rows.indices.contains(i) { r.rows[i][c] = n }
            store.doc?.tables["default:regions"] = r; store.scheduleRender(immediate: true)
        }
        await wait(0.6); await idle(); await wait(1); grab(w, "scan-named")
        let line = store.scanGeom().map { [$0.p0.x / size.width, $0.p0.y / size.height, $0.p1.x / size.width, $0.p1.y / size.height] } ?? t
        var refs: [String] = []
        func keep() async { store.save(); await idle(); if let u = store.docURL { refs.append(store.ref(for: u)) } }
        await keep()
        for (n, f) in [(N("Whole wire", "整根線材"), "overview.tif"), (N("Sub-element", "子單元"), "photo.tif")] {
            store.newDoc(from: ph); store.setName(n); store.addMicrograph(dir.appendingPathComponent(f)); await idle(); await wait(1)
            if f == "photo.tif" {
                store.setOption("marks", .array([.object(["t": .string("line"), "p": .array(line.map { .number(Double($0)) }), "c": .string("yellow")])])); await idle()
            }
            await keep()
        }
        store.newDoc(from: mu); store.setName(N("Nb3Sn wire", "Nb3Sn 線材"))
        if var t = store.doc?.tables["default:panels"], let c = t.columns.firstIndex(of: "fig") {
            t.rows = Array(t.rows.prefix(3)); for (i, r) in refs.enumerated() where t.rows.indices.contains(i) { t.rows[i][c] = r }
            store.doc?.tables["default:panels"] = t
        }
        store.setOption("layout", .string("AAB;AAC")); store.scheduleRender(immediate: true); await idle(); await wait(1.2); store.toast = nil; await wait(0.4)
        grab(w, "scan-panels")
        if let d = store.doc, let plain = try? Engine.plain(d), let r = try? await store.engine.request(["cmd": "render", "doc": plain, "dpi": 400]), let p = r["png"] as? String {
            try? FileManager.default.copyItem(atPath: p, toPath: out.appendingPathComponent("scan-final.png").path)
        }
    }

    static func shots(_ w: NSWindow) async {
        let demo = out.appendingPathComponent("scan")
        if FileManager.default.fileExists(atPath: demo.path) { await scanDemo(w, demo); return }
        UserDefaults.standard.set("recent", forKey: "libOpen")
        w.setFrame(NSRect(x: 40, y: 60, width: 1280, height: 800), display: true)
        store.newProject(kind: "paper"); store.deactivateProject(); store.toast = nil
        await make("bar", N("Hardness vs. doping", "硬度與摻雜量"))
        await make("compare", N("Ragone comparison", "Ragone 對比"))
        await make("photo", N("Powder morphology", "粉末形貌"), ["sb_style": .string("outline")])
        await make("xrd", N("XRD, doped series", "摻雜系列 XRD"))
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
        await wait(1)
        grab(w, "app")

        // 拼版：照片、XRD、直條、對比
        if let s = store.specs.first(where: { $0.id == "multi" }) {
            store.newDoc(from: s); store.setName(N("Microstructure and properties", "顯微組織與性能"))
            if var t = store.doc?.tables["default:panels"], let c = t.columns.firstIndex(of: "fig") {
                let names = [N("Powder morphology", "粉末形貌"), N("XRD, doped series", "摻雜系列 XRD"), N("Hardness vs. doping", "硬度與摻雜量"), N("Ragone comparison", "Ragone 對比")]
                for (i, n) in names.enumerated() where t.rows.indices.contains(i) {
                    if let u = store.myDocs.first(where: { $0.pearliteName == n }) { t.rows[i][c] = store.ref(for: u) }
                }
                store.doc?.tables["default:panels"] = t; store.scheduleRender(immediate: true)
            }
            await idle(); await wait(1)
            grab(w, "multi-panel")
            store.save(); await idle()
        }

        // 動圖：截一張表格的圖 → 辨識 → 匯入 → 圖（table.png 由 make_shots.py --table 先畫好）
        let table = out.appendingPathComponent("table.png")
        if let s = store.specs.first(where: { $0.id == "line" }), FileManager.default.fileExists(atPath: table.path), let key = s.modes.first(where: { $0.id == "plain" })?.tables.first?.key {
            store.newDoc(from: s); store.setName(N("Capacity vs. temperature", "容量與退火溫度"))
            store.doc?.mode = "plain"
            for k in store.doc?.tables.keys.map({ $0 }) ?? [] { store.doc?.tables[k]?.rows = [] }
            store.setOptions(["xlim": .null, "ylim": .null]); store.scheduleRender(immediate: true)
            await idle(); await wait(0.6)
            grab(w, "ocr-0")
            store.ocrBusy = true; await wait(0.4); grab(w, "ocr-1")
            let t = try? await store.readTablePicture(table, .builtin)
            store.ocrBusy = false
            print("OCR", key, t?.rows ?? [])
            offer(t); await wait(1); grab(w, "ocr-2")
            pressImport(); await idle(); await wait(1.2); store.toast = nil; await wait(0.4)
            grab(w, "ocr-3")
            try? (t?.rows.map { $0.joined(separator: "\t") }.joined(separator: "\n") ?? "").write(to: out.appendingPathComponent("ocr-read.txt"), atomically: true, encoding: .utf8)
        }

        // 動圖：點 Y 軸標題，把 Specific 改成 Discharge
        if let s = store.specs.first(where: { $0.id == "line" }) {
            store.newDoc(from: s); store.setName(N("Capacity vs. temperature", "容量與退火溫度")); await idle(); await wait(0.6)
            var n = 0, cursor: [[String: Any]] = []
            func frame(_ p: CGPoint, _ hold: Double, down: Bool = false) {
                grab(w, String(format: "edit-%03d", n)); cursor.append(["x": p.x, "y": p.y, "hold": hold, "down": down]); n += 1
            }
            guard let target = middle("text:ylabel") else { return }
            let from = CGPoint(x: paper.midX + 60, y: paper.midY + 40)
            frame(from, 0.5)
            for k in 1...6 {
                let f = CGFloat(k) / 6, e = f * f * (3 - 2 * f)
                frame(CGPoint(x: from.x + (target.x - from.x) * e, y: from.y + (target.y - from.y) * e), 0.06)
            }
            point("text:ylabel", false); await wait(0.2); frame(target, 0.5)
            point("text:ylabel", true); await wait(0.8)
            frame(target, 0.7, down: true)
            func text(_ v: NSView) -> NSTextView? { if let t = v as? NSTextView, t.string.hasPrefix("Specific"), t.isEditable { return t }; for x in v.subviews { if let t = text(x) { return t } }; return nil }
            if let tv = w.contentView.flatMap(text) {
                w.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: 0, length: 8)); await wait(0.15); frame(target, 0.45)
                tv.insertText("", replacementRange: tv.selectedRange())
                for ch in "Discharge" { tv.insertText(String(ch), replacementRange: tv.selectedRange()); await wait(0.04); frame(target, 0.09) }
            }
            await wait(1.2); await idle()
            frame(target, 1.1)
            let blank = CGPoint(x: paper.midX, y: paper.maxY + 60)
            point(nil, true); w.makeFirstResponder(nil); await wait(0.6)
            frame(blank, 1.8)
            try? JSONSerialization.data(withJSONObject: ["frames": cursor, "width": w.frame.width, "paper": [paper.minX, paper.minY, paper.width, paper.height]])
                .write(to: out.appendingPathComponent("edit.json"))
            store.save(); await idle()
        }
    }
}
