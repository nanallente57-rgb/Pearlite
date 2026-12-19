// 介面測試：自己依序打開每一種圖、照片的三個畫面、專案頁、檢查、設定，每到一頁就把自己的視窗存成圖。
// 只在 tests/ui.sh 編的測試版裡（-D UITEST），正式版沒有這一段。用自己的資料夾和設定，不碰使用者的
import AppKit
import SwiftUI

@MainActor enum UITest {
    static let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["UITEST_OUT"] ?? "/tmp/uitest")
    static var only: [String] { (ProcessInfo.processInfo.environment["UITEST_ONLY"] ?? "").split(separator: ",").map(String.init) }
    static var store: Store { PearliteApp.store }
    static var point: (String?, Bool) -> Void = { _, _ in }
    static var offer: (TableData?) -> Void = { _ in }       // 把辨識好的表格放進表格（出現匯入預覽）
    static var pressImport: () -> Void = {}
    static var snap: (ScanGeom, CGFloat) -> ScanGeom? = { _, _ in nil }      // 拖掃描線時的吸附：回傳吸到的位置
    static var showSnapped: (Bool) -> Void = { _ in }
    static var paper = CGRect.zero                       // 畫布上那張圖的位置（視窗座標，左上角為原點）

    static func start() { Task { await run(); NSApp.terminate(nil) } }

    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func idle() async {
        await wait(0.4)
        for _ in 0..<150 where store.busy || store.checking || !store.folderWorking.isEmpty { await wait(0.2) }
        await wait(0.5)
    }

    /// 把視窗畫進圖片（App 畫自己的視窗，不需要螢幕錄製權限）
    static func shot(_ name: String, _ w: NSWindow?) async {
        guard let w, let v = w.contentView?.superview ?? w.contentView, only.isEmpty || only.contains(where: { name.hasPrefix($0) }),
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    /// 設定面板捲到底／回到頂
    static func scroll(_ w: NSWindow, toEnd: Bool) -> Bool {
        func all(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(all) }
        guard let root = w.contentView, let sv = all(root).filter({ $0.convert($0.bounds, to: nil).minX > w.frame.width / 2 && $0.frame.height > 300 }).first,
              let d = sv.documentView, d.frame.height > sv.contentView.bounds.height + 8 else { return false }
        let y = toEnd ? d.frame.height - sv.contentView.bounds.height : 0
        sv.contentView.scroll(to: NSPoint(x: 0, y: d.isFlipped ? y : (toEnd ? 0 : d.frame.height)))
        sv.reflectScrolledClipView(sv.contentView)
        return true
    }

    /// 識圖三種來源各讀一次測試表格；自己的模型連到 tests/mock_api.py（假的服務，檢查送出去的格式）
    static func ocr() async {
        var lines: [String] = []
        for s in OCRSource.available {
            for svc in s == .api ? OCRService.allCases : [.claude] {
                UserDefaults.standard.set(svc.rawValue, forKey: "ocrService")
                if s == .api { svc.model = "test-model" }
                guard let u = ModelOCR.sample() else { continue }
                let t = Date(), name = s == .api ? "api/\(svc.rawValue)" : s.rawValue
                do { lines.append("\(name) \(try await store.readTablePicture(u, s).rows) \(String(format: "%.1f", Date().timeIntervalSince(t)))s") }
                catch { lines.append("\(name) ✗ \(error.localizedDescription)") }
                if s == .api { do { lines.append("  models \(try await ModelOCR.models(svc))") } catch { lines.append("  models ✗ \(error.localizedDescription)") } }
            }
        }
        try? lines.joined(separator: "\n").write(to: out.appendingPathComponent("ocr.txt"), atomically: true, encoding: .utf8)
    }

    static func run() async {
        for _ in 0..<600 where store.specs.isEmpty { await wait(0.1) }
        guard let w = NSApp.windows.first(where: PearliteApp.isMain) else { return }
        let tall = Double(ProcessInfo.processInfo.environment["UITEST_HEIGHT"] ?? "") ?? 1500
        w.setFrame(NSRect(x: 40, y: 0, width: 1240, height: tall), display: true)
        await idle()
        if ProcessInfo.processInfo.environment["UITEST_SHOTS"]?.isEmpty == false { await shots(w); return }
        for s in store.specs {
            store.newDoc(from: s)
            await idle()
            await shot("fig-" + s.id, w)
            if scroll(w, toEnd: true) { await wait(0.5); await shot("fig-\(s.id)-2", w); _ = scroll(w, toEnd: false) }
            if s.id == "photo" || s.id == "linescan" {
                for m in (s.id == "photo" ? [MicroMode.crop, .measure, .marks] : [.crop]) {
                    store.microMode = m; store.photoEditing = true
                    await wait(1)
                    await shot("photo-\(s.id)-\(m.rawValue)", w)
                }
                store.photoEditing = false
            }
            if ["photo", "bar", "multi"].contains(s.id) { store.save(); await idle() }
        }
        await shot("toast-save", w)
        // 選單列面板：放進一般視窗裡拍（真的面板只有點選單列才會出現）
        let panel = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 320, height: 620), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: StatusMenu().environmentObject(store))
        panel.contentView = host; panel.setContentSize(host.fittingSize); panel.orderBack(nil)
        await wait(1.5)
        await shot("menu-panel", panel)
        panel.close()
        await ocr()
        store.newProject(kind: "paper")
        if let pu = store.projects.first { store.openProject(pu) }
        await idle()
        await shot("project-empty", w)
        if let pu = store.projectURL {
            for u in store.myDocs { store.addToProject(store.ref(for: u), pu) }
            store.openProject(pu)
        }
        await idle(); await wait(2)
        await shot("project", w)
        await store.checkProject()
        await wait(1)
        await shot("project-check", w)
        if let m = NSApp.mainMenu?.items.first?.submenu, let k = m.items.firstIndex(where: { $0.keyEquivalent == "," }) { m.performActionForItem(at: k) }
        await wait(1)
        for i in 0..<3 {
            UserDefaults.standard.set(i, forKey: "com_apple_SwiftUI_Settings_selectedTabIndex")
            await wait(0.7)
            await shot("settings-\(i)", NSApp.windows.first { $0 !== w && $0.isVisible && $0.styleMask.contains(.titled) })
        }
    }
}
