// Pearlite 2：專案（第二步）——一篇論文、或一份彙整（畢業論文、申報書、綜述）用到的圖。
// 專案只放參照（id:固定編號），同一張圖可以同時在好幾個專案；編號（Figure 1、S1、2.1）自動排；
// 統一樣式（期刊、字體、子圖標號）在縮圖和匯出時套用，原圖不改；「全部匯出」一次存成 Figure 1.pdf…
import AppKit
import SwiftUI

extension Store {
    static let projectStyleKeys = ["journal", "typeface", "panel_style"]

    // ── 讀寫 ─────────────────────────────────────────────────────────
    func reloadProjects() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Store.projDir, includingPropertiesForKeys: nil)) ?? []
        projects = urls.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var info: [URL: (id: String, kind: String)] = [:]
        for u in projects { if let p = loadProject(u) { info[u] = (p.id, p.kind) } }
        projectInfo = info
        if let a = activeProject, !projects.contains(a) { activeProject = nil }   // 選中的專案被刪了：回到整個圖庫
    }

    func loadProject(_ url: URL) -> Project? {
        let mt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if let c = projectCache[url], c.0 == mt { return c.1 }
        guard let data = try? Data(contentsOf: url), let p = try? JSONDecoder().decode(Project.self, from: data) else {
            projectCache[url] = nil
            return nil
        }
        projectCache[url] = (mt, p)
        return p
    }

    func writeProject(_ p: Project, to url: URL) {
        let old = loadProject(url)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(p), (try? data.write(to: url)) != nil,
           let mt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
            projectCache[url] = (mt, p)
        }
        // 開了自動更新：編號、圖、樣式、格式變了 → 整份重新匯出（檔名跟著新的編號）
        if p.autoExport == true, let o = old,
           o.items != p.items || o.label != p.label || o.numbering != p.numbering || o.style != p.style
            || o.formats != p.formats || o.autoExport != true || o.name != p.name {
            scheduleAutoExport(url)
        }
    }

    func url(forProject ref: String) -> URL? {
        guard ref.hasPrefix("proj:") else { return nil }
        let id = String(ref.dropFirst(5))
        return projectInfo.first { $0.value.id == id }?.key
    }

    func projectRef(_ url: URL) -> String? { projectInfo[url].map { "proj:" + $0.id } }

    func openProject(_ url: URL) {
        guard let p = loadProject(url) else { message = T("打不開這個專案"); return }
        project = p; projectURL = url; selection = "p:" + url.path; photoEditing = false
        if activeProject != url { activeProject = url }
    }

    /// 在側邊欄點了專案：選中（打開專案頁）；已經選中又在看它時再點一次＝取消選中，回到整個圖庫
    /// 按下去時列表的選取先變（打開專案、記下 openedByClick），放開時才收到這一下點擊：同一下就跳過，
    /// 之後再點（多快都行）＝取消。1 秒內沒收到放開（例如用方向鍵選的）就當沒這回事
    func tapProject(_ url: URL) {
        if let o = openedByClick, o.url == url, Date().timeIntervalSince(o.at) < 1.0 { openedByClick = nil; return }
        openedByClick = nil
        if activeProject == url, projectURL == url, project != nil { deactivateProject() }
    }

    /// 取消選中專案（再點一次專案、或按圖庫標題旁的「全部」）：底色和側邊欄的選取一起拿掉，圖庫顯示全部
    func deactivateProject() {
        guard activeProject != nil else { return }
        activeProject = nil
        if selection?.hasPrefix("p:") == true { selection = nil }
        message = T("已顯示整個圖庫")
    }

    /// 工作範圍裡的圖：專案的圖、裡面拼版的每一格、用專案素材資料夾做的圖
    func refreshScope() {
        guard let u = activeProject, let p = loadProject(u) else { if !scopeRefs.isEmpty { scopeRefs = [] }; return }
        let n = scope(of: p)
        if n != scopeRefs { scopeRefs = n }                 // 沒變就不通知（側邊欄不用重畫）
    }

    /// 一個專案範圍裡的圖（選中的專案有快取 scopeRefs）
    func scope(of p: Project) -> Set<String> {
        // 不能直接回傳 scopeRefs：refreshScope 正是靠這裡重算（以前會一直回傳舊的，加了圖也不更新）
        let key = "\(p.id)|\(p.items.hashValue)|\(p.folder ?? "")|\(libraryVersion)"
        if let c = scopeCache[key] { return c }
        var out = Set<String>()
        for r in numbered(p).map(\.ref) {
            out.insert(r)
            if let du = url(forRef: r), docTemplates[du] == "multi", let d = loadDoc(du) { panelRefs(of: d).forEach { out.insert($0) } }
        }
        if let f = p.folder {
            for (src, urls) in docSources where src.hasPrefix(f + "/") { urls.forEach { out.insert(ref(for: $0)) } }
        }
        if scopeCache.count > 50 { scopeCache.removeAll() }
        scopeCache[key] = out
        return out
    }

    var activeProjectName: String? { activeProject?.pearliteName }

    func newProject(kind: String) {
        let base = L10n.canonical(kind == "paper" ? "新論文" : "新彙整")     // 檔名用英文（New Paper），畫面照語言
        var url = Store.projDir.appendingPathComponent(base + ".json"); var i = 2
        while FileManager.default.fileExists(atPath: url.path) { url = Store.projDir.appendingPathComponent("\(base) \(i).json"); i += 1 }
        let p = Project(id: UUID().uuidString, name: url.deletingPathExtension().lastPathComponent, kind: kind,
                        numbering: kind == "collection" ? "chapter" : nil, style: nil, items: [])
        writeProject(p, to: url)
        reloadProjects()
        openProject(url)
    }

    /// 改專案（馬上存）
    func updateProject(_ f: (inout Project) -> Void) {
        guard var p = project, let url = projectURL else { return }
        f(&p)
        project = p
        writeProject(p, to: url)
        if url == activeProject { refreshScope() }
    }

    /// 改專案名稱：檔名跟著改（打完字才改，不是每打一個字就搬檔案）
    func renameProject(_ name: String) {
        let safe = L10n.canonical(name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "／"))
        guard !safe.isEmpty, let url = projectURL, project?.name != safe || url.deletingPathExtension().lastPathComponent != safe else { return }
        var target = url
        if url.deletingPathExtension().lastPathComponent != safe {
            var new = Store.projDir.appendingPathComponent(safe + ".json"); var i = 2
            while FileManager.default.fileExists(atPath: new.path) { new = Store.projDir.appendingPathComponent("\(safe) \(i).json"); i += 1 }
            if (try? FileManager.default.moveItem(at: url, to: new)) != nil { target = new }
        }
        if activeProject == url { activeProject = target }
        projectURL = target; selection = "p:" + target.path
        updateProject { $0.name = target.deletingPathExtension().lastPathComponent }
        reloadProjects()
    }

    func deleteProject(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        if activeProject == url { activeProject = nil }
        if projectURL == url {
            project = nil; projectURL = nil
            if let first = specs.first { newDoc(from: first) }
        }
        reloadProjects()
    }

    // ── 編號 ─────────────────────────────────────────────────────────
    struct NumberedFigure { let ref: String; let label: String; let item: Int; let sub: Int? }

    /// 論文的正文圖（補充資料分隔之前）
    func mainFigures(_ p: Project) -> [String] {
        var out: [String] = []
        for it in p.items {
            if it.t == "si" { break }
            if it.t == "fig", let r = it.ref { out.append(r) }
        }
        return out
    }

    /// 每張圖的編號：論文＝Figure 1…，補充資料分隔之後 Figure S1…；
    /// 彙整＝按章節（章節標題分章：Figure 2.1）或連續（Figure 1, 2…）；整篇論文放進來＝它的正文圖照順序排進來
    func numbered(_ p: Project) -> [NumberedFigure] {
        var out: [NumberedFigure] = []
        var n = 0, s = 0, ch = 0, k = 0, inSI = false
        let byChapter = p.kind == "collection" && (p.numbering ?? "chapter") == "chapter"
        let word = p.label ?? "Figure", sep = ["圖", "图"].contains(word) ? "-" : "."      // 中文學位論文習慣「圖 3-2」
        func next() -> String {
            if p.kind == "paper" {
                if inSI { s += 1; return "\(word) S\(s)" }
                n += 1; return "\(word) \(n)"
            }
            if byChapter { if ch == 0 { ch = 1 }; k += 1; return "\(word) \(ch)\(sep)\(k)" }
            n += 1; return "\(word) \(n)"
        }
        for (i, it) in p.items.enumerated() {
            switch it.t {
            case "si": inSI = true
            case "head": ch += 1; k = 0
            case "fig": if let r = it.ref { out.append(NumberedFigure(ref: r, label: next(), item: i, sub: nil)) }
            case "proj":
                if let r = it.ref, let u = url(forProject: r), let sp = loadProject(u) {
                    for (j, r2) in mainFigures(sp).enumerated() { out.append(NumberedFigure(ref: r2, label: next(), item: i, sub: j)) }
                }
            default: break
            }
        }
        return out
    }

    // ── 樣式、縮圖 ────────────────────────────────────────────────────
    func loadDoc(_ url: URL) -> Doc? {
        guard let data = try? Data(contentsOf: url), var d = try? JSONDecoder().decode(Doc.self, from: data) else { return nil }
        if d.template == "grouped" { d.template = "bar" }
        return d
    }

    /// 套上專案的統一樣式（只蓋掉專案有設的）；標註粗細、大小是「整組預設」：圖自己設過的照圖的
    func styled(_ d: Doc, _ p: Project) -> Doc {
        var d = d
        for (k, v) in p.style ?? [:] where v != .null && k != "mark_lw" && k != "mark_size" { d.options[k] = v }
        return d
    }

    func styleSignature(_ p: Project) -> String {
        (p.style ?? [:]).filter { $0.value != .null }.sorted { $0.key < $1.key }.map { "\($0.key)=\(Store.text($0.value))" }.joined(separator: ",")
    }

    static func stableHash(_ s: String) -> String {
        var h: UInt64 = 5381
        for b in s.utf8 { h = (h &* 33) &+ UInt64(b) }
        return String(h, radix: 36)
    }

    func thumbnail(ref: String, project p: Project) async -> NSImage? {
        guard let u = url(forRef: ref), let d0 = loadDoc(u) else { return nil }
        let mt = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return await engineThumb(styled(d0, p), key: Store.stableHash("\(u.path)|\(Int(mt))|\(styleSignature(p))"))
    }

    // ── 加入、複製、匯出 ──────────────────────────────────────────────
    /// 從側邊欄把一張圖加進某個專案（論文：放在補充資料分隔之前）
    func addToProject(_ ref: String, _ url: URL, before: Int? = nil) {
        guard var p = (projectURL == url ? project : nil) ?? loadProject(url) else { return }
        if p.items.contains(where: { $0.t == "fig" && $0.ref == ref }) { message = T("這張圖已經在「\(L10n.display(p.name))」裡"); return }
        let it = ProjectItem(t: "fig", ref: ref)
        if let b = before, p.items.indices.contains(b) { p.items.insert(it, at: b) }
        else if p.kind == "paper", let si = p.items.firstIndex(where: { $0.t == "si" }) { p.items.insert(it, at: si) } else { p.items.append(it) }
        writeProject(p, to: url)
        if projectURL == url { project = p }
        if url == activeProject { refreshScope() }
        message = T("已加入「\(L10n.display(p.name))」")
    }

    /// 這張圖複製一份給這個專案用（之後在專案裡改它不影響原圖；例如同一張圖在論文和申報書裡要不同的樣子）
    func forkFigure(item i: Int) {
        guard let p = project, p.items.indices.contains(i), let ref = p.items[i].ref, let u = url(forRef: ref),
              let data = try? Data(contentsOf: u),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let newID = UUID().uuidString
        let name = "\(L10n.canonical(u.deletingPathExtension().lastPathComponent))（\(p.name)）".replacingOccurrences(of: "/", with: "／")
        obj["id"] = newID; obj["name"] = name
        let dest = uniqueURL(for: name)
        guard let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              (try? out.write(to: dest)) != nil else { message = T("複製失敗"); return }
        reloadMyDocs()
        updateProject { $0.items[i].ref = "id:" + newID }
        message = T("已複製成「\(dest.pearliteName)」：之後改它不會動到原圖")
    }

    /// 現在這張圖屬於哪個專案（拼版選圖時，專案的圖排前面）：從專案打開的那個，不然是第一個放了它的專案
    func contextProject() -> Project? {
        if let u = activeProject, let p = loadProject(u) { return p }
        if let u = backToProject, let p = loadProject(u) { return p }
        guard let du = docURL else { return nil }
        let r = ref(for: du)
        for u in projects { if let p = loadProject(u), p.items.contains(where: { $0.ref == r }) { return p } }
        return nil
    }

    /// 從專案打開一張圖來改；畫布上方有「回到專案」
    func openFromProject(_ ref: String) {
        guard let u = url(forRef: ref) else { message = T("找不到這張圖"); return }
        let back = projectURL
        open(u)
        backToProject = back
    }

    /// 全部匯出：每張圖照編號存成 Figure 1.pdf…（套用專案樣式），放在 output/專案名稱/，另存一份圖目錄
    func exportProject(formats: [String]) async {
        guard let p = project, let pu = projectURL else { return }
        guard !numbered(p).isEmpty else { message = T("專案裡還沒有圖"); return }
        busy = true
        defer { busy = false }
        await exportFigures(p, pu, formats: formats, only: nil, auto: false)
    }

    func exportFolder(_ p: Project) -> URL {
        if let d = p.exportDir { return URL(fileURLWithPath: d) }     // 勾了「匯出到指定資料夾」
        return DataDir.exports.appendingPathComponent(p.name.replacingOccurrences(of: "/", with: "／"))
    }

    /// 選專案要匯出到的資料夾
    func pickProjectExportDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = T("選擇")
        panel.message = T("選擇專案匯出的資料夾")
        if let d = project?.exportDir { panel.directoryURL = URL(fileURLWithPath: d) }
        if panel.runModal() == .OK, let u = panel.url { updateProject { $0.exportDir = u.path } }
    }

    /// 匯出專案的圖：only＝nil 是全部（另外清掉舊編號的檔、寫圖目錄）；auto＝自動更新（提示短一點）
    func exportFigures(_ p: Project, _ pu: URL, formats: [String], only: Set<String>?, auto: Bool) async {
        let folder = exportFolder(p), safe = folder.lastPathComponent
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = numbered(p).filter { only == nil || only!.contains($0.ref) }
        guard !list.isEmpty else { return }
        var lines: [String] = [], made: Set<String> = [], missing = 0
        for f in list {
            guard let u = url(forRef: f.ref), let d0 = loadDoc(u) else { missing += 1; continue }
            do {
                let reply = try await engine.request(["cmd": "export", "doc": try Engine.plain(styled(d0, p)), "name": f.label,
                                                      "folder": folder.path, "formats": formats])
                for path in reply["files"] as? [String] ?? [] { made.insert(URL(fileURLWithPath: path).lastPathComponent) }
                lines.append("\(f.label)\t\(u.pearliteName)")
            } catch {
                message = T("\(f.label) 匯出失敗：\(error.localizedDescription)")
                return
            }
        }
        if only == nil {
            // 上次匯出、這次已經沒有的編號（例如拿掉一張圖之後）移到垃圾桶，資料夾裡只留這次的
            let old = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for u in old where !made.contains(u.lastPathComponent)
                && u.lastPathComponent.range(of: #"^(Figure|Fig\.|圖|图) S?[\d.\-]+\.(pdf|png|tiff|svg)$"#, options: .regularExpression) != nil {
                try? FileManager.default.trashItem(at: u, resultingItemURL: nil)
            }
            try? (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent(T("圖目錄.txt")), atomically: true, encoding: .utf8)
        }
        let what = auto ? (only != nil && lines.count <= 3 ? lines.map { $0.components(separatedBy: "\t")[0] }.joined(separator: L10n.comma) : T("\(lines.count) 張圖"))
                        : T("\(lines.count) 張圖")
        let place = p.exportDir == nil ? "Exports › " + L10n.display(safe) : safe
        toast = Toast(text: (auto ? T("已自動更新「\(place)」裡的 \(what)") : T("已匯出 \(what)到「\(place)」"))
                      + (missing > 0 ? T("（\(missing) 張找不到，沒匯出）") : ""),
                      actionTitle: T("在 Finder 中顯示"), files: [folder])
    }

    /// 某個選項的選擇（範本裡找得到的那一個）：給專案樣式用
    func optionChoices(_ key: String) -> [[String]] {
        let k = key == "panel_style" ? "panel_label" : key          // 子圖標號的樣式放在拼版的「子圖標號」那一列
        for s in specs { if let o = s.options.first(where: { $0.key == k }), let c = o.choices { return c } }
        return []
    }

    /// 這張拼版裡有幾張圖庫的照片圖（「照片」那一區兩張以上才顯示）
    func multiPhotoCount() -> Int {
        panelRefs().filter { r in url(forRef: r).map { docTemplates[$0] == "photo" } ?? false }.count
    }
}

/// 底部提示（專案頁也要看得到匯出完成）
struct ToastBar: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if let t = store.toast {
            HStack(spacing: 12) {
                Text(t.text).font(.callout).lineLimit(2)
                if let a = t.actionTitle {
                    Button(a) { NSWorkspace.shared.activateFileViewerSelecting(t.files); store.toast = nil }
                        .buttonStyle(.glass)
                }
                Button { store.toast = nil } label: { Image(systemName: "xmark").font(.caption.weight(.semibold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 9)
            .glassEffect(.regular, in: .capsule)
            .frame(maxWidth: 620)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: t.id) {
                try? await Task.sleep(for: .seconds(t.actionTitle == nil ? 4 : 8))
                if store.toast?.id == t.id { store.toast = nil }
            }
        }
    }
}

// ── 拼版的統一：照片的標註、比例尺照多數的圖；和拼版不一樣的列出來 ─────────────
extension Store {
    nonisolated static let barKeys: [(String, JSONValue)] = [("sb_style", .string("classic")), ("sb_pos", .string("lower right")),
                                                 ("sb_color", .string("auto")), ("sb_label", .bool(true)), ("sb_box", .bool(false))]
    struct PanelPhoto {
        let ref: String; let url: URL; let name: String; let letter: String
        let hasMarks: Bool; let lw: String; let size: String
        let hasBar: Bool; let bar: [String: JSONValue]
    }
    struct PhotoUnifyInfo {
        let lw: String; let size: String; let marksAuto: Bool
        let bar: [String: JSONValue]; let barAuto: Bool
        let panels: [PanelPhoto]; let keep: Set<String>
        func marksDiffer(_ p: PanelPhoto) -> Bool { p.hasMarks && (p.lw != lw || p.size != size) }
        func barDiffers(_ p: PanelPhoto) -> Bool { p.hasBar && Store.barKeys.contains { p.bar[$0.0] != bar[$0.0] } }
    }

    /// 目前這張拼版放了哪些圖（參照）
    func panelRefs() -> [String] {
        guard let d = doc, d.template == "multi" else { return [] }
        return panelRefs(of: d)
    }

    func panelRefs(of d: Doc) -> [String] {
        guard let t = d.tables.first(where: { $0.key.hasSuffix(":panels") })?.value, let ci = t.columns.firstIndex(of: "fig") else { return [] }
        return t.rows.compactMap { ci < $0.count && !$0[ci].isEmpty ? $0[ci] : nil }
    }

    /// 拼版裡有幾張圖表（座標軸對齊兩張以上才用得到）
    func multiChartCount() -> Int {
        panelRefs().filter { r in
            if r.hasPrefix("file:") || r.hasPrefix("filec:") { return false }
            if r.hasPrefix("tpl:") { return !["photo", "multi"].contains(String(r.dropFirst(4))) }
            guard let u = url(forRef: r), let t = docTemplates[u] else { return false }
            return t != "photo" && t != "multi"
        }.count
    }

    /// 拼版的照片統一（和引擎 multi_mark_style、multi_bar_style 一樣：自己選的；沒選＝照多數，平手照預設）
    func photoUnifyInfo() -> PhotoUnifyInfo? {
        guard let d = doc, d.template == "multi" else { return nil }
        var panels: [PanelPhoto] = []
        for (k, r) in panelRefs(of: d).enumerated() {
            guard let u = url(forRef: r), let sd = loadDoc(u), sd.template == "photo" else { continue }
            var hasMarks = false
            if case .array(let ms)? = sd.options["marks"], !ms.isEmpty { hasMarks = true }
            let hasBar = sd.options["scalebar"] != .bool(false) && !(sd.options["photo"]?.string ?? "").isEmpty
            var bar: [String: JSONValue] = [:]
            for (key, dv) in Store.barKeys { let v = sd.options[key] ?? .null; bar[key] = v == .null ? dv : v }
            guard hasMarks || hasBar else { continue }
            panels.append(PanelPhoto(ref: r, url: u, name: u.pearliteName, letter: FigureList.letter(k),
                                     hasMarks: hasMarks, lw: sd.options["mark_lw"]?.string ?? "normal",
                                     size: sd.options["mark_size"]?.string ?? "normal", hasBar: hasBar, bar: bar))
        }
        func pick(_ key: String, _ vals: [JSONValue], _ dv: JSONValue) -> JSONValue {
            if let v = d.options[key], v != .null { return v }
            guard !vals.isEmpty else { return dv }
            var c: [String: Int] = [:]
            for v in vals { c[Store.text(v), default: 0] += 1 }
            let top = c.values.max() ?? 0
            return c[Store.text(dv)] == top ? dv : vals.first { c[Store.text($0)] == top } ?? dv
        }
        let mk = panels.filter(\.hasMarks), bk = panels.filter(\.hasBar)
        var bar: [String: JSONValue] = [:]
        for (key, dv) in Store.barKeys { bar[key] = pick(key, bk.compactMap { $0.bar[key] }, dv) }
        let keep: Set<String> = { if case .array(let a)? = d.options["mark_keep"] { return Set(a.compactMap(\.string)) }; return [] }()
        return PhotoUnifyInfo(lw: pick("mark_lw", mk.map { .string($0.lw) }, .string("normal")).string ?? "normal",
                              size: pick("mark_size", mk.map { .string($0.size) }, .string("normal")).string ?? "normal",
                              marksAuto: (d.options["mark_lw"] ?? .null) == .null && (d.options["mark_size"] ?? .null) == .null,
                              bar: bar, barAuto: Store.barKeys.allSatisfy { (d.options[$0.0] ?? .null) == .null },
                              panels: panels, keep: keep)
    }

    /// 某一格：維持它自己的標註和比例尺（不跟著拼版）
    func setMarkKeep(_ ref: String, _ on: Bool) {
        var keep: [String] = { if case .array(let a)? = doc?.options["mark_keep"] { return a.compactMap(\.string) }; return [] }()
        keep.removeAll { $0 == ref }
        if on { keep.append(ref) }
        setOption("mark_keep", keep.isEmpty ? .null : .array(keep.map { .string($0) }))
    }

    /// 把那張圖本身的比例尺樣式改成和拼版一樣（改原圖的檔案）；標註在下面的 matchFigureMarks
    func matchFigurePhoto(_ pp: PanelPhoto, _ info: PhotoUnifyInfo) {
        if pp.hasBar {
            Store.editJSONFile(pp.url) { obj in
                guard var o = obj["options"] as? [String: Any] else { return false }
                for (key, _) in Store.barKeys {
                    switch info.bar[key] {
                    case .string(let s)?: o[key] = s
                    case .bool(let b)?: o[key] = b
                    default: break
                    }
                }
                obj["options"] = o
                return true
            }
        }
        if pp.hasMarks {
            matchFigureMarks(pp.url, ref: pp.ref, lw: info.lw, size: info.size)
        } else {
            setMarkKeep(pp.ref, false)
            markRefresh += 1
            thumbs.removeAll()
            autoExportAfterSave(pp.url)
            message = T("「\(L10n.display(pp.name))」本身的比例尺也改成和拼版一樣了")
            scheduleRender(immediate: true)
        }
    }

    /// 把那張圖本身的標註粗細、大小改成和拼版一樣（改原圖的檔案）
    func matchFigureMarks(_ u: URL, ref: String, lw: String, size: String) {
        let ok = Store.editJSONFile(u) { obj in
        guard var o = obj["options"] as? [String: Any] else { return false }
        // 單個標註舊的寫法（bold 這種）先換成相對原本全部的檔數，全部改了它們跟著移
        let oldLw = o["mark_lw"] as? String ?? "normal", oldSz = o["mark_size"] as? String ?? "normal"
        if var ms = o["marks"] as? [[String: Any]] {
            for k in ms.indices {
                if let v = ms[k]["lw"] as? String, MarkStyle.lwLevels[v] != nil {
                    ms[k]["lw"] = MarkStyle.relText(MarkStyle.rel(v, base: oldLw, MarkStyle.lwLevels)) as Any?
                }
                if let v = ms[k]["sz"] as? String, MarkStyle.szLevels[v] != nil {
                    ms[k]["sz"] = MarkStyle.relText(MarkStyle.rel(v, base: oldSz, MarkStyle.szLevels)) as Any?
                }
                if ms[k]["lw"] is NSNull || (ms[k]["lw"] as Any?) == nil { ms[k].removeValue(forKey: "lw") }
                if ms[k]["sz"] is NSNull || (ms[k]["sz"] as Any?) == nil { ms[k].removeValue(forKey: "sz") }
            }
            o["marks"] = ms
        }
        if lw == "normal" { o.removeValue(forKey: "mark_lw") } else { o["mark_lw"] = lw }
        if size == "normal" { o.removeValue(forKey: "mark_size") } else { o["mark_size"] = size }
        obj["options"] = o
        return true
        }
        guard ok else { return }
        setMarkKeep(ref, false)
        markRefresh += 1
        thumbs.removeAll()
        autoExportAfterSave(u)
        message = T("「\(u.pearliteName)」本身的標註、比例尺也改成和拼版一樣了")
        scheduleRender(immediate: true)
    }
}
