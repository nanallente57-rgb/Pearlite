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

    static func shots(_ w: NSWindow) async {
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
