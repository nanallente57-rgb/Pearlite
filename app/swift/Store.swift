// Pearlite 2：整個 App 的狀態（範本、圖庫、目前編輯的圖、預覽）。
import AppKit
import SwiftUI

@MainActor
final class Store: ObservableObject {
    static let myDir = DataDir.library
    /// 新圖的名字開頭（「未命名 折線」「Untitled Line」）
    static let untitled = T("未命名") + " "
    static let projDir = DataDir.projects

    @Published var specs: [Spec] = []
    @Published var palettes: [PaletteSpec] = []
    @Published var cmaps: [PaletteSpec] = []           // 色帶（曲面、系列）：按鈕上畫的漸層
    @Published var myDocs: [URL] = []
    @Published var doc: Doc?
    @Published var docURL: URL?                 // nil＝還沒存成圖庫
    @Published var backTo: URL?                 // 從拼版打開某一格的圖：畫布上出現「回到拼版」
    @Published var backToProject: URL?          // 從專案打開某張圖：畫布上出現「回到專案」
    @Published var tableCommand: TableCommand?  // 選單／快捷鍵：匯入、貼上、識圖（交給主要那張表格做）
    @Published var docTemplates: [URL: String] = [:]   // 圖庫各是哪種範本（拼版的子圖清單用）
    @Published var docIDs: [URL: String] = [:] {       // 圖庫各自的固定編號
        didSet { idIndex = Dictionary(docIDs.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a }) }
    }
    private var idIndex: [String: URL] = [:]           // 固定編號 → 檔案（url(forRef:) 不用每次整個圖庫找一遍）
    var libraryVersion = 0                             // 圖庫重新讀過幾次（專案範圍的快取用）
    var projectCache: [URL: (Date, Project)] = [:]     // 專案檔：修改時間沒變就不重讀
    var scopeCache: [String: Set<String>] = [:]        // 專案範圍（專案內容＋圖庫版本沒變就不重算）
    @Published var docSources: [String: [URL]] = [:]   // 原始檔（資料夾裡的照片、數據）→ 用它做的圖
    @Published var docSourceMtime: [URL: Double] = [:] // 做圖時原始檔的修改時間（原檔改過了可以重新讀取）
    @Published var projects: [URL] = []                // 專案（論文、彙整）
    @Published var projectInfo: [URL: (id: String, kind: String)] = [:]
    @Published var project: Project?                   // 正在看的專案（有值＝右邊顯示專案頁，不是畫布）
    /// 選中的專案（工作範圍）：選了以後打開別的圖它還是選中的；圖庫只列這個專案的圖、拼版選圖先列它的圖、新存的圖加進它。再點一次專案才取消
    @Published var activeProject: URL? = UserDefaults.standard.string(forKey: "activeProject").map { URL(fileURLWithPath: $0) } {
        didSet { UserDefaults.standard.set(activeProject?.path, forKey: "activeProject"); refreshScope() }
    }
    @Published var scopeRefs: Set<String> = []        // 工作範圍裡的圖（專案的圖、拼版裡的每一格、素材資料夾做的圖）
    var openedByClick: (url: URL, at: Date)?           // 側邊欄這一下點擊打開了哪個專案（同一下的放開不算「再點一次」）
    @Published var projectURL: URL?
    var thumbs: [String: NSImage] = [:] {              // 專案頁、選圖的小縮圖（太多就清掉重來，記憶體不會一直長）
        didSet { if thumbs.count > 400 { thumbs.removeAll() } }
    }
    @Published var markRefresh = 0                     // 改了別張圖的標註大小：拼版的清單重算
    @Published var folderWorking = ""                  // 素材做成圖的進度（3／14）
    var pendingProjectAdd: URL?                        // 數據檔做成的新圖：第一次存檔時加進這個專案
    var folderCache: [String: (Date, [FolderItem])] = [:]
    @Published var preview: NSImage?
    @Published var sizeText = ""
    @Published var renderError: String?
    @Published var renderDetail: String?
    @Published var busy = false
    @Published var toast: Toast?                // 匯出完成之類的提示（視窗底部，不跳對話框）
    @Published var checkResult: CheckResult?    // 投稿前檢查的結果（哪個專案、找到什麼）
    @Published var checking = false
    var autoExportTasks: [URL: Task<Void, Never>] = [:]   // 專案改了：等一下再整份重新匯出（連續改只匯一次）
    @Published var hits: [Hit] = []             // 圖上可以點的東西
    @Published var docSerial = 0                // 換了一張圖就 +1（讓畫布收起正在編輯的東西）
    @Published var showPanel = true             // 右邊的玻璃設定面板（可以收進右邊）
    @Published var notes: [String] = []        // 擬合結果之類的文字（圖下面顯示，可以複製）
    @Published var pendingReset: PendingReset?  // 換回範例／清空前先在原地問一次
    private(set) var lastErrMode = "mean"       // 關掉誤差棒再打開時，回到上次用的輸入方式
    @Published var selection: String?           // 側邊欄選到的項目
    @Published var iconPreset = AppIcon.current { didSet { AppIcon.choose(iconPreset) } }
    @Published var ocrBusy = false
    @Published var ocrSlow = false              // 內建辨識第一次要準備半分鐘：等太久時說明一下
    @Published var photoEditing = false         // 畫布換成照片：直接拖掃描線（線掃）
    @Published var liveStrip = false            // 方向鍵微調照片條：新圖還沒畫好前，畫布自己先畫照片條
    @Published var microMode = MicroMode.crop   // 照片＋比例尺：畫布上在裁切還是量比例尺
    var selectedMark: Int?                      // 在成品圖上點了哪個標註（打開標註畫面時先選好它）
    var pendingLinescan: [String: Any]?         // 剛匯入的 EDAX 線掃帶的資訊（照片、掃描線）
    private var liveRendering = false, liveAgain = false
    var openMain: (() -> Void)?                 // 關掉視窗後（留在選單列）再打開用
    private var booted = false

    let engine = Engine()
    private var renderTask: Task<Void, Never>?

    var message: String? {
        get { toast?.text }
        set { toast = newValue.map { Toast(text: $0) } }
    }

    var spec: Spec? { doc.flatMap { d in specs.first { $0.id == d.template } } }
    var mode: ModeSpec? { spec?.modes.first { $0.id == doc?.mode } ?? spec?.modes.first }

    // ── 啟動 ─────────────────────────────────────────────────────────
    func boot() async {
        guard !booted else { return }           // 視窗關掉再打開時不要重來
        booted = true
        do {
            try engine.start()
            let reply = try await engine.request(["cmd": "specs"])
            // 預設名稱（範本名、新論文…）：任何語言的寫法都認得，存檔用英文、畫面照語言
            L10n.registerDefaults(((reply["specs"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String } + ["新論文", "新彙整", "未命名"])
            let data = try JSONSerialization.data(withJSONObject: L10n.translateReply(reply))   // 範本、設定名稱照介面語言
            let decoded = try JSONDecoder().decode(SpecsReply.self, from: data)
            specs = decoded.specs
            palettes = decoded.palettes
            cmaps = decoded.cmaps ?? []
            try? FileManager.default.createDirectory(at: Store.myDir, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(at: Store.projDir, withIntermediateDirectories: true)
            reloadMyDocs()
            reloadProjects()
            if let first = specs.first { newDoc(from: first) }
            if OCRSource.current == .builtin {
                Task.detached(priority: .background) { try? await Task.sleep(for: .seconds(3)); await TableOCR.warm() }
            }
        } catch {
            renderError = T("無法開始畫圖，請重新開啟 Pearlite（\(error.localizedDescription)）")
        }
    }

    /// 在 Finder 打開資料夾（圖庫、專案、照片、匯出都在裡面）
    static func openDataFolder() {
        try? FileManager.default.createDirectory(at: DataDir.root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(DataDir.root)
    }

    func reloadMyDocs() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Store.myDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        myDocs = urls.filter { $0.pathExtension == "json" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        struct Src: Decodable { let source: String?; let source_mtime: Double? }
        struct Head: Decodable { let template: String; let id: String?; let options: Src? }
        var tpl: [URL: String] = [:], ids: [URL: String] = [:], srcs: [String: [URL]] = [:], smt: [URL: Double] = [:]
        var seen = Set<String>()
        for u in myDocs {
            guard let data = try? Data(contentsOf: u), let h = try? JSONDecoder().decode(Head.self, from: data) else { continue }
            tpl[u] = h.template
            if let src = h.options?.source { srcs[src, default: []].append(u); smt[u] = h.options?.source_mtime ?? 0 }
            if let id = h.id, !id.isEmpty, !seen.contains(id) { ids[u] = id; seen.insert(id) }
            else if let id = Store.giveID(u) { ids[u] = id; seen.insert(id) }   // 舊的圖（或複製出來編號重複的）：補一個固定編號（修改時間不變）
        }
        docTemplates = tpl; docIDs = ids; docSources = srcs; docSourceMtime = smt
        libraryVersion += 1
        refreshScope()
        for (u, t) in tpl where t == "multi" { migrateFile(u) }     // 舊的拼版：參照換成固定編號（一次就好）
    }

    /// 直接改一個 JSON 檔（圖庫的圖、不打開它）：讀 → 改 → 寫回。change 回傳 false＝沒改，不寫；
    /// keepDate＝修改時間照舊（內部整理，圖庫的「最近」排序不動）。大家共用這一個，寫法一致
    @discardableResult
    static func editJSONFile(_ url: URL, keepDate: Bool = false, _ change: (inout [String: Any]) -> Bool) -> Bool {
        guard let data = try? Data(contentsOf: url),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], change(&obj) else { return false }
        let mtime = keepDate ? (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate : nil
        guard let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              (try? out.write(to: url)) != nil else { return false }
        if let mtime { try? FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path) }
        return true
    }

    /// 改了圖庫裡某張圖的樣子（看得到的改變）：寫回，開了自動更新的專案跟著重新匯出
    @discardableResult
    func editDoc(_ url: URL, _ change: (inout [String: Any]) -> Bool) -> Bool {
        guard Store.editJSONFile(url, change) else { return false }
        autoExportAfterSave(url)
        return true
    }

    /// 拼版檔裡的「doc:名稱」換成「id:固定編號」，直接寫回檔案（修改時間不變）
    private func migrateFile(_ url: URL) {
        Store.editJSONFile(url, keepDate: true) { obj in migrateRefs(in: &obj) }
    }

    private func migrateRefs(in obj: inout [String: Any]) -> Bool {
        var changed = false
        let conv = { (r: String) -> String in
            guard r.hasPrefix("doc:"), let u = self.url(forRef: r), let id = self.docIDs[u] else { return r }
            changed = true
            return "id:" + id
        }
        if var tables = obj["tables"] as? [String: Any] {
            for (k, v) in tables {
                guard var t = v as? [String: Any], let cols = t["columns"] as? [String], let ci = cols.firstIndex(of: "fig"),
                      let rows = t["rows"] as? [[Any]] else { continue }
                t["rows"] = rows.map { r -> [Any] in
                    var r = r
                    if ci < r.count, let sv = r[ci] as? String { r[ci] = conv(sv) }
                    return r
                }
                tables[k] = t
            }
            obj["tables"] = tables
        }
        if var opts = obj["options"] as? [String: Any], let zs = opts["zooms"] as? [[String: Any]] {
            opts["zooms"] = zs.map { z -> [String: Any] in
                var z = z
                for k in ["from", "to"] { if let sv = z[k] as? String { z[k] = conv(sv) } }
                return z
            }
            obj["options"] = opts
        }
        return changed
    }

    /// 給還沒有固定編號的圖補上（只加 "id"，其他不動；修改時間照舊，排序不會亂）
    static func giveID(_ url: URL) -> String? {
        let id = UUID().uuidString
        return editJSONFile(url, keepDate: true) { $0["id"] = id; return true } ? id : nil
    }

    /// 圖庫的種類：照片、線掃、圖表、拼版
    static func kind(ofTemplate t: String?) -> String {
        switch t ?? "" {
        case "photo": return "photo"
        case "linescan": return "linescan"
        case "multi": return "multi"
        default: return "chart"
        }
    }

    /// 拼版、專案裡的參照 → 圖庫的檔案（id:固定編號；舊的 doc:名稱 也認）
    func url(forRef ref: String) -> URL? {
        if ref.hasPrefix("id:") { return idIndex[String(ref.dropFirst(3))] }
        if ref.hasPrefix("doc:") {
            let u = Store.myDir.appendingPathComponent(String(ref.dropFirst(4)) + ".json")
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
        return nil
    }

    /// 這張圖的參照（有固定編號就用編號）
    func ref(for url: URL) -> String {
        docIDs[url].map { "id:" + $0 } ?? "doc:" + url.deletingPathExtension().lastPathComponent
    }

    /// 選項目前的值（沒設過＝範本預設，再沒有就是第一個選項）；清掉的（null）＝空字串
    func currentChoice(_ key: String) -> String {
        if let v = doc?.options[key] { return Store.text(v) }
        if let v = spec?.defaults.options[key] { return Store.text(v) }
        return spec?.options.first { $0.key == key }?.choices?.first?.first ?? ""
    }

    static func text(_ v: JSONValue) -> String {
        switch v {
        case .string(let s): return s
        case .bool(let b): return b ? "true" : ""
        case .number(let d): return String(format: "%g", d)
        default: return ""
        }
    }

    /// showIf／hideIf 的條件：每個設定都是列出的值之一（"@set"＝有值、"@empty"＝沒有值）
    func conditionMet(_ c: [String: [String]]) -> Bool {
        c.allSatisfy { key, allowed in
            let v = currentChoice(key)
            return allowed.contains { $0 == "@set" ? !v.isEmpty : ($0 == "@empty" ? v.isEmpty : $0 == v) }
        }
    }

    func tableVisible(_ t: TableSpec) -> Bool { !(t.hideIf.map(conditionMet) ?? false) }

    /// 「要另一個設定打開才顯示」：開關是開的，或選了東西（例如照片）
    static func truthy(_ v: JSONValue?) -> Bool {
        switch v {
        case .bool(let b)?: return b
        case .string(let s)?: return !s.isEmpty
        default: return false
        }
    }

    static let vectorExts: Set<String> = ["pdf", "svg"]

    /// PDF、SVG（draw.io、Illustrator、Origin 匯出的圖）：用系統內建的讀法轉成高解析度 PNG 放進 images，只轉這一次，
    /// 之後跟一般圖片一樣（不用另外裝東西、不影響平常的速度）。約 1200 dpi（線條圖期刊要的），長邊最多 6000 像素；底色補白
    func importVector(_ url: URL) -> String? {
        guard let im = NSImage(contentsOf: url), im.size.width > 0, im.size.height > 0 else { message = T("讀不出這個檔案"); return nil }
        var scale = 1200.0 / 72.0
        let long = max(im.size.width, im.size.height)
        if long * scale > 6000 { scale = 6000 / long }
        let w = max(1, Int(im.size.width * scale)), h = max(1, Int(im.size.height * scale))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = im.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: im.size).fill()
        im.draw(in: NSRect(origin: .zero, size: im.size))
        NSGraphicsContext.restoreGraphicsState()
        let dir = DataDir.images
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = String(UUID().uuidString.prefix(8)) + "-" + url.deletingPathExtension().lastPathComponent + ".png"
        guard let png = rep.representation(using: .png, properties: [:]),
              (try? png.write(to: dir.appendingPathComponent(name))) != nil else { message = T("轉換失敗"); return nil }
        return "images/" + name
    }

    /// 把選的照片複製進 Pearlite 的 images 資料夾（原檔搬走也不會壞），回傳存在設定裡的相對路徑
    func importPhoto(_ url: URL) -> String? {
        if Store.vectorExts.contains(url.pathExtension.lowercased()) { return importVector(url) }
        let dir = DataDir.images
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = String(UUID().uuidString.prefix(8)) + "-" + url.lastPathComponent
        do {
            try FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(name))
            // 儀器的資訊檔（Hitachi、JEOL、EDAX 的同名 .txt：每像素大小、倍率）一起複製，比例尺才讀得到
            for ext in ["txt", "TXT"] {
                let side = url.deletingPathExtension().appendingPathExtension(ext)
                if FileManager.default.fileExists(atPath: side.path) {
                    try? FileManager.default.copyItem(at: side, to: dir.appendingPathComponent((name as NSString).deletingPathExtension + "." + ext))
                    break
                }
            }
            return "images/" + name
        } catch { message = T("照片複製失敗：\(error.localizedDescription)"); return nil }
    }

    // ── 自己選的符號（平常自動）──────────────────────────────────────
    static let symbols: [(code: String, name: String)] = [
        ("o", T("● 圓")), ("s", T("■ 方")), ("^", T("▲ 三角")), ("v", T("▼ 倒三角")),
        ("D", T("◆ 菱形")), ("p", T("⬟ 五邊形")), ("h", T("⬢ 六邊形")), ("*", T("★ 星")),
    ]

    func marker(_ option: String, _ name: String) -> String? {
        if case .object(let d)? = doc?.options[option], case .string(let s)? = d[name] { return s }
        return nil
    }

    func setMarker(_ option: String, _ name: String, _ code: String?) {
        var d: [String: JSONValue] = [:]
        if case .object(let old)? = doc?.options[option] { d = old }
        d[name] = code.map { .string($0) }
        if code == nil { d.removeValue(forKey: name) }
        setOption(option, .object(d))
    }

    // ── 快捷鍵：匯入 ⇧⌘I、貼上 ⇧⌘V、識圖 ⇧⌘O ─────────────────────────────
    var canUseTable: Bool { doc != nil && spec?.figures == nil }

    func send(_ action: TableCommand.Action) {
        guard canUseTable else { return }
        showPanel = true                        // 表格在設定面板裡：收起來時先拉出來
        tableCommand = TableCommand(action: action)
    }

    /// 有開關的表格（標準卡片、內插小圖）現在開著嗎
    func tableOn(_ key: String) -> Bool {
        doc?.options[key]?.bool ?? spec?.defaults.options[key]?.bool ?? false
    }

    // ── 拼版：每一格放哪張圖 ───────────────────────────────────────────
    /// 可以放進拼版的圖：圖庫（拼版本身除外）、各範本的範例
    var figureChoices: (docs: [String], templates: [Spec]) {     // docs＝參照（id:…）
        let docs = myDocs.filter { docTemplates[$0] != "multi" }.map { ref(for: $0) }
        return (docs, specs.filter { $0.id != "multi" })
    }

    /// 拼版選圖的種類：照片類（照片、線掃）、圖表類（其他範本）
    var figureKinds: (photos: [Spec], charts: [Spec]) {
        let all = specs.filter { $0.id != "multi" }
        return (all.filter { ["photo", "linescan"].contains($0.id) }, all.filter { !["photo", "linescan"].contains($0.id) })
    }

    /// 這一格的圖是哪一種範本
    /// 本機圖片（原樣放進拼版）：file:＝照片類、filec:＝圖表類（標號放外面）
    static func isLocalImage(_ ref: String) -> Bool { ref.hasPrefix("file:") || ref.hasPrefix("filec:") }


    func refTemplate(_ ref: String) -> String? {
        if ref.hasPrefix("file:") || ref.hasPrefix("filec:") { return "photo" }
        if ref.hasPrefix("tpl:") { return String(ref.dropFirst(4)) }
        if let u = url(forRef: ref) {
            let t = docTemplates[u]
            return t == "grouped" ? "bar" : t
        }
        return nil
    }

    /// 圖庫裡某一種範本的圖：（名稱、參照）
    func docs(ofTemplate t: String) -> [(name: String, ref: String)] {
        myDocs.filter { (docTemplates[$0] == "grouped" ? "bar" : docTemplates[$0]) == t }
            .map { ($0.pearliteName, ref(for: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// 選圖用的小縮圖：照片圖、本機圖片直接讀圖檔（快）；圖表請引擎畫一張小的（照圖的修改時間記住，不重畫）
    func figureThumb(_ ref: String) async -> NSImage? {
        let t = refTemplate(ref)
        if ref.hasPrefix("file:") || ref.hasPrefix("filec:") || t == "photo", let p = photoPath(ofRef: ref), !p.isEmpty {
            let u = DataDir.resolve(p)
            if let im = fileThumb(u) { return im }
        }
        guard let u = url(forRef: ref), let d0 = loadDoc(u) else { return nil }
        return await engineThumb(d0, key: Store.stableHash("plain|\(u.path)|\(Int(Store.mtime(u)))"))
    }

    /// 請引擎畫一張小縮圖（同一個 key 只畫一次：記憶體裡有就用，引擎那邊也存檔）
    func engineThumb(_ d: Doc, key: String) async -> NSImage? {
        if let im = thumbs[key] { return im }
        guard let plain = try? Engine.plain(d),
              let reply = try? await engine.request(["cmd": "thumb", "doc": plain, "key": key, "dpi": 50]),
              let path = reply["png"] as? String, let im = NSImage(contentsOfFile: path) else { return nil }
        thumbs[key] = im
        return im
    }

    /// 圖庫裡某張照片圖用的照片檔（file: 參照＝本機圖片本身）
    func photoPath(ofRef ref: String) -> String? {
        if ref.hasPrefix("file:") { return String(ref.dropFirst(5)) }
        if ref.hasPrefix("filec:") { return String(ref.dropFirst(6)) }
        guard let u = url(forRef: ref), let data = try? Data(contentsOf: u),
              let d = try? JSONDecoder().decode(Doc.self, from: data) else { return nil }
        return d.options["photo"]?.string
    }

    /// 拼版「放大自 → 自動找位置」：在 from 那張照片裡找 to 那張拍的地方，在 from 加一個框，回傳框的序號
    func locateZoom(from: String, to: String) async -> Int? {
        guard let big = photoPath(ofRef: from), let small = photoPath(ofRef: to), let u = url(forRef: from) else { return nil }
        let reply = try? await engine.request(["cmd": "locate_photo", "big": big, "small": small])
        guard let f = reply?["found"] as? [String: Any], let b = f["box"] as? [Double], b.count == 4 else { return nil }
        var nBefore = 0
        let ok = editDoc(u) { obj in
            var opts = obj["options"] as? [String: Any] ?? [:]
            var marks = opts["marks"] as? [[String: Any]] ?? []
            nBefore = marks.filter { ($0["t"] as? String) == "box" }.count
            marks.append(["t": "box", "p": b.map { ($0 * 1e5).rounded() / 1e5 }])
            opts["marks"] = marks
            obj["options"] = opts
            return true
        }
        return ok ? nBefore : nil
    }

    /// 某張照片圖裡的框（拼版的「放大自」用）：每個框的名稱
    func boxes(in ref: String) -> [String] {
        guard let u = url(forRef: ref), let data = try? Data(contentsOf: u),
              let d = try? JSONDecoder().decode(Doc.self, from: data), case .array(let a)? = d.options["marks"] else { return [] }
        var out: [String] = []
        for v in a {
            guard case .object(let o) = v, o["t"]?.string == "box" else { continue }
            let s = o["s"]?.string ?? ""
            out.append(s.isEmpty ? T("框 \(out.count + 1)") : T("框 \(out.count + 1)「\(MarkText.plain(s))」"))
        }
        return out
    }

    func figureName(_ ref: String) -> String {
        if ref.hasPrefix("file:") { return PhotoBlockName.display(String(ref.dropFirst(5))) }
        if ref.hasPrefix("filec:") { return PhotoBlockName.display(String(ref.dropFirst(6))) }
        if let u = url(forRef: ref) { return u.pearliteName }
        if ref.hasPrefix("id:") { return T("（找不到這張圖）") }
        if ref.hasPrefix("doc:") { return String(ref.dropFirst(4)) }
        if ref.hasPrefix("tpl:") { return T("範例：\(specs.first { "tpl:" + $0.id == ref }?.name ?? String(ref.dropFirst(4)))") }
        return ref.isEmpty ? T("（空）") : ref
    }

    /// 打開拼版裡某一格的圖來改；拼版還沒存就先存，改完可以從畫布上方回來
    func openFigure(_ ref: String) {
        guard let url = url(forRef: ref) else { message = T("找不到這張圖"); return }
        if docURL == nil { save(); toast = Toast(text: T("已先把拼版存進圖庫")) }
        let back = docURL
        open(url)
        backTo = back
    }

    // ── 開圖、存圖 ────────────────────────────────────────────────────
    func newDoc(from spec: Spec) {
        var d = spec.defaults
        d.name = Store.untitled + spec.name
        doc = d; docURL = nil; selection = "t:" + spec.id; docSerial += 1; backTo = nil; backToProject = nil; photoEditing = false; project = nil; projectURL = nil
        pendingProjectAdd = nil
        scheduleRender(immediate: true)
    }

    func open(_ url: URL) {
        guard let data = try? Data(contentsOf: url), var d = try? JSONDecoder().decode(Doc.self, from: data) else {
            message = T("打不開這個檔案"); return
        }
        if d.template == "grouped" { d.template = "bar" }     // 分組柱狀圖已經併進柱狀圖
        d.name = L10n.display(d.name)                          // 預設名稱照目前語言顯示（存檔時換回英文）
        if d.options["arrange"]?.string == "3d", d.options["stack3d"] == nil { d.options["stack3d"] = .bool(true) }  // 舊的「排列：立體」
        if let seq = d.options["sequential"]?.bool, d.options["bar_colors"] == nil {        // 舊的直條「由淺到深」
            d.options["bar_colors"] = .string(seq ? "Blues" : "palette")
        }
        if d.id == nil { d.id = docIDs[url] }
        if d.template == "multi" { migrateRefs(&d) }
        doc = d; docURL = url; selection = "d:" + url.path; docSerial += 1; backTo = nil; backToProject = nil; photoEditing = false; project = nil; projectURL = nil
        pendingProjectAdd = nil
        scheduleRender(immediate: true)
    }

    /// 拼版裡舊的「doc:名稱」換成固定編號（之後改名也不會斷）
    private func migrateRefs(_ d: inout Doc) {
        let conv = { (r: String) -> String in
            guard r.hasPrefix("doc:"), let u = self.url(forRef: r), let id = self.docIDs[u] else { return r }
            return "id:" + id
        }
        for (k, t) in d.tables {
            guard let ci = t.columns.firstIndex(of: "fig") else { continue }
            var t2 = t
            t2.rows = t.rows.map { r in var r = r; if ci < r.count { r[ci] = conv(r[ci]) }; return r }
            d.tables[k] = t2
        }
        if case .array(let zs)? = d.options["zooms"] {
            d.options["zooms"] = .array(zs.map { z in
                guard case .object(var o) = z else { return z }
                for k in ["from", "to"] { if let s = o[k]?.string { o[k] = .string(conv(s)) } }
                return .object(o)
            })
        }
    }

    /// 存檔；還沒存過就用目前的名字建立新檔
    func save() {
        guard var d = doc else { return }
        if d.id == nil { d.id = UUID().uuidString; doc = d }
        if d.name.hasPrefix(Store.untitled) { d.name = String(d.name.dropFirst(Store.untitled.count)); doc = d }
        var safe = d.name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "／")
        if safe.isEmpty { safe = T("未命名") }
        safe = L10n.canonical(safe)                 // 沒改過的預設名稱（「折線」「Line 2」）存成英文，畫面照語言
        d.name = L10n.canonical(d.name)
        var url = docURL ?? uniqueURL(for: safe)
        if let old = docURL, old.deletingPathExtension().lastPathComponent != safe {   // 改過名字：檔名跟著改
            for (u, t) in docTemplates where t == "multi" { migrateFile(u) }   // 改名前：還用舊名字參照的拼版先換成固定編號
            let new = uniqueURL(for: safe)
            if (try? FileManager.default.moveItem(at: old, to: new)) != nil { url = new }
        }
        do {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let isNew = docURL == nil
            let data = try enc.encode(d)
            if !isNew, url == docURL, (try? Data(contentsOf: url)) == data { return }      // 內容沒變就不寫：修改時間、「最近」的順序才不會亂跳
            try data.write(to: url, options: .atomic)                                        // 先寫好再換上去，寫到一半斷電也不會壞檔
            docURL = url; selection = "d:" + url.path
            reloadMyDocs()
            if isNew, let pu = pendingProjectAdd ?? activeProject {   // 新存的圖：加進選中的專案（數據檔做的圖加進來源專案）
                pendingProjectAdd = nil
                addToProject(ref(for: url), pu)
                refreshScope()
            }
            autoExportAfterSave(url)
        } catch { message = T("存檔失敗：\(error.localizedDescription)") }
    }

    func uniqueURL(for name: String) -> URL {
        var url = Store.myDir.appendingPathComponent(name + ".json"); var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = Store.myDir.appendingPathComponent("\(name) \(i).json"); i += 1
        }
        return url
    }

    /// 直接在畫布上改名字；存過的圖停手後自動存（檔名一起改）
    func setName(_ name: String) {
        guard doc != nil, doc!.name != name else { return }
        doc!.name = name
        if docURL != nil { autosave() }
    }

    func deleteDoc(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        if docURL == url { docURL = nil }
        reloadMyDocs()
    }

    // ── 修改 ─────────────────────────────────────────────────────────
    func setOption(_ key: String, _ value: JSONValue) {
        guard doc != nil else { return }
        doc!.options[key] = value; changed()
    }

    /// 一次改好幾個設定（只重畫一次）
    func setOptions(_ kv: [String: JSONValue]) {
        guard doc != nil, !kv.isEmpty else { return }
        for (k, v) in kv { doc!.options[k] = v }
        changed()
    }

    /// 換輸入方式。目標表格如果還是範本的範例數據（沒動過），就把目前的數據帶過去
    /// （重複值 → 平均值＋SD、平均值 → 第一次量測），不用重打樣品名稱。
    func setMode(_ id: String) {
        guard let d = doc, d.mode != id, let spec else { return }
        if d.mode != "plain" { lastErrMode = d.mode }
        let target = spec.modes.first { $0.id == id }
        let from = mode?.store ?? d.mode, to = target?.store ?? id
        let untouched = (target?.tables ?? []).allSatisfy { t in
            let k = "\(to):\(t.key)"
            return d.tables[k] == nil || d.tables[k] == spec.defaults.tables[k]
        }
        guard from != to, untouched, d.tables.keys.contains(where: { $0.hasPrefix(from + ":") && d.tables[$0] != spec.defaults.tables[$0] }) else {
            withAnimation(.snappy(duration: 0.28)) { doc!.mode = id }
            changed(); return
        }
        Task {
            if let reply = try? await engine.request(["cmd": "convert", "doc": try Engine.plain(d), "to": id]),
               let raw = reply["tables"], let data = try? JSONSerialization.data(withJSONObject: raw),
               let tables = try? JSONDecoder().decode([String: TableData].self, from: data) {
                for (k, t) in tables { doc?.tables[k] = t }
            }
            withAnimation(.snappy(duration: 0.28)) { doc?.mode = id }
            changed()
        }
    }

    /// 誤差棒開關：關＝無誤差棒；開＝回到上次用的輸入方式
    var errorBarsOn: Bool { doc?.mode != "plain" }
    var hasErrorBars: Bool { spec?.modes.contains { $0.id == "plain" } ?? false }
    func setErrorBars(_ on: Bool) { setMode(on ? lastErrMode : "plain") }

    /// 照目前的輸入方式、開關狀態、組數篩選要顯示的設定項目
    func visibleOptions(_ opts: [OptionSpec]) -> [OptionSpec] {
        let n = groupCount
        return opts.filter { o in
            (o.modes == nil || o.modes!.contains(doc?.mode ?? "")) &&
            (o.requires == nil || Store.truthy(doc?.options[o.requires!])) &&
            (o.showIf.map(conditionMet) ?? true) && !(o.hideIf.map(conditionMet) ?? false) &&
            (o.groups == nil || (o.groups == "single" ? n <= 1 : n > 1))
        }
    }

    /// 有標籤頁的表格目前有幾組
    var groupCount: Int {
        guard let t = mode?.tables.first(where: { $0.group != nil }), let g = t.group else { return 1 }
        let data = table(t.key)
        guard let gi = data.columns.firstIndex(of: g.key) else { return 1 }
        return Set(data.rows.compactMap { gi < $0.count && !$0[gi].isEmpty ? $0[gi] : nil }).count
    }

    // ── 換回範例數據、清空表格（先在原地問一次）──────────────────────────
    enum ResetAction { case example(ExampleSpec), clear }
    struct PendingReset { let message: String; let button: String; let action: ResetAction }

    func askReset(_ a: ResetAction) {
        switch a {
        case .example(let ex):
            pendingReset = PendingReset(message: T("以「\(L10n.tr(ex.name))」取代目前的數據？"), button: T("取代"), action: a)
        case .clear:
            pendingReset = PendingReset(message: T("清空所有表格？"), button: T("清空"), action: a)
        }
    }

    func confirmReset() {
        guard let r = pendingReset, doc != nil, let spec else { return }
        pendingReset = nil
        switch r.action {
        case .example(let ex):
            doc!.tables = ex.tables
            for (k, v) in ex.options { doc!.options[k] = v }
        case .clear:
            for t in mode?.tables ?? [] {
                let k = storeKey(t.key)
                var cols = spec.defaults.tables[k]?.columns ?? t.columns.compactMap(\.key)
                if let ex = t.extra, !ex.editableHeader {      // 重複值留 3 次
                    cols = cols.filter { c in t.columns.contains { $0.key == c } } + (1...3).map { "\(ex.prefix)\($0)" }
                }
                var row = Array(repeating: "", count: cols.count)
                if let g = t.group, let gi = cols.firstIndex(of: g.key) { row[gi] = g.prefix + (g.next == "number" ? "1" : "A") }
                doc!.tables[k] = TableData(columns: cols, rows: [row])
            }
        }
        changed()
    }

    /// 目前輸入方式的數據存在哪張表
    func storeKey(_ key: String) -> String { "\(mode?.store ?? doc?.mode ?? ""):\(key)" }

    // ── 給「在圖上直接改」用的繫結 ─────────────────────────────────────
    func optionText(_ key: String) -> Binding<String> {
        Binding(get: { [unowned self] in self.doc?.options[key]?.string ?? "" },
                set: { [unowned self] in self.setOption(key, .string($0)) })
    }

    /// 按欄名讀寫表格的一格（雷達圖「維度」區塊用）
    func cell(_ key: String, _ r: Int, _ name: String) -> Binding<String> {
        Binding(get: { [unowned self] in
            let t = self.table(key)
            guard let c = t.columns.firstIndex(of: name), r < t.rows.count, c < t.rows[r].count else { return "" }
            return t.rows[r][c]
        }, set: { [unowned self] v in
            var t = self.table(key)
            guard r < t.rows.count else { return }
            if !t.columns.contains(name) { t.columns.append(name); for i in t.rows.indices { t.rows[i].append("") } }
            let c = t.columns.firstIndex(of: name)!
            while t.rows[r].count <= c { t.rows[r].append("") }
            t.rows[r][c] = v
            self.setTable(key, t)
        })
    }

    func cellText(_ h: Hit) -> Binding<String> {
        let key = h.table ?? "", r = h.row ?? 0, c = h.col ?? 0
        return Binding(get: { [unowned self] in
            let rows = self.table(key).rows
            return r < rows.count && c < rows[r].count ? rows[r][c] : ""
        }, set: { [unowned self] v in
            var t = self.table(key)
            guard r < t.rows.count else { return }
            while t.rows[r].count <= c { t.rows[r].append("") }
            t.rows[r][c] = v
            self.setTable(key, t)
        })
    }

    /// 「編輯數據」：照目前的版面打開放表格的地方
    func revealData() {
        showPanel = true
    }

    func table(_ key: String) -> TableData {
        guard let d = doc else { return TableData(columns: [], rows: []) }
        return d.tables[storeKey(key)] ?? TableData(columns: [], rows: [])
    }

    func setTable(_ key: String, _ t: TableData) {
        guard doc != nil else { return }
        doc!.tables[storeKey(key)] = t; changed()
    }

    /// 表格裡有沒有打過東西
    func hasData(_ key: String) -> Bool { table(key).rows.contains { $0.contains { !$0.isEmpty } } }

    func removeRow(_ key: String, _ r: Int) {
        var t = table(key)
        guard r < t.rows.count else { return }
        t.rows.remove(at: r); setTable(key, t)
    }

    /// 拖動區域的交界：區域表裡等於舊值的「起」「訖」都改成新值（相鄰兩區一起動）。
    /// 表格還是空的（交界是自動判斷出來的）就先把自動判斷的結果填進去
    func moveBoundary(_ old: Double, to new: Double, span: Double, autoRows: [[String]]? = nil) {
        let key = spec?.modes.flatMap(\.tables).first { $0.auto == true }?.key ?? "regions"
        var t = table(key)
        if !hasData(key), let rows = autoRows { t = TableData(columns: ["x0", "x1", "label"], rows: rows) }
        guard let c0 = t.columns.firstIndex(of: "x0"), let c1 = t.columns.firstIndex(of: "x1") else { return }
        let text = Store.roundForAxis(new, span: span)
        for r in t.rows.indices {
            for c in [c0, c1] where c < t.rows[r].count {
                if let x = Double(t.rows[r][c].trimmingCharacters(in: .whitespaces)), abs(x - old) < 1e-6 * max(1, abs(old)) {
                    t.rows[r][c] = text
                }
            }
        }
        setTable(key, t)
    }

    /// 拖出來的數值只留到 X 軸範圍的約 1/500（12 μm 的軸＝小數兩位），不會多出量不到的位數
    static func roundForAxis(_ v: Double, span: Double) -> String {
        let dec = max(0, min(6, Int((-log10(max(abs(span), 1e-9) / 500)).rounded(.up))))
        let p = pow(10, Double(dec))
        return String(format: "%g", (v * p).rounded() / p)
    }

    /// 剛匯入 EDAX 線掃：同資料夾的照片、掃描線在照片上的位置也一起放好；區域是空的就自動判斷
    func applyPendingLinescan() {
        guard let info = pendingLinescan else { return }
        pendingLinescan = nil
        guard doc?.template == "linescan" else { return }
        var kv: [String: JSONValue] = ["xlim": .null]
        // 已經換算成成分的檔案：Y 軸不是計數（自己改過標題的不動）
        if let unit = info["unit"] as? String, doc?.options["ylabel"]?.string ?? "" == "Intensity (counts)" { kv["ylabel"] = .string("Content (\(unit))") }
        var note = T("已匯入 EDAX 線掃")
        if let img = info["image"] as? String, let rel = importPhoto(URL(fileURLWithPath: img)),
           let s = info["start"] as? [Double], let e = info["end"] as? [Double], let r = info["res"] as? [Double],
           s.count == 2, e.count == 2, r.count == 2, r[0] > 0, r[1] > 0 {
            kv["photo"] = .string(rel)
            kv["scan"] = .array([s[0] / r[0], s[1] / r[1], e[0] / r[0], e[1] / r[1]].map { .number(($0 * 1e5).rounded() / 1e5) })
            kv["scan_exact"] = .bool(true)                 // 儀器給的位置：拖之前不吸附
            kv["curve_h"] = .null
            note = T("已匯入 EDAX 線掃：照片 \((img as NSString).lastPathComponent)、掃描線位置都帶進來了")
        }
        setOptions(kv)
        if !hasData("regions") { Task { await autofill("regions") } }
        message = T("\(note)。元素太多可以在表格下面關掉不畫的")
    }

    /// 「自動判斷」：照數據自動填表（線掃的區域＝成分變化明顯的地方分區）
    func autofill(_ key: String) async {
        guard let d = doc, let plain = try? Engine.plain(d) else { return }
        do {
            let reply = try await engine.request(["cmd": "autofill", "doc": plain, "table": key])
            let cols = reply["columns"] as? [String] ?? [], rows = reply["rows"] as? [[String]] ?? []
            guard !rows.isEmpty else { message = T("線掃數據裡沒有明顯的成分變化，請自己加區域"); return }
            withAnimation(.snappy(duration: 0.3)) { setTable(key, TableData(columns: cols, rows: rows)) }
            message = T("照成分變化分成 \(rows.count) 區；名稱、邊界都可以再改")
        } catch { message = T("自動判斷失敗：\(error.localizedDescription)") }
    }

    private func changed() {
        scheduleRender()
        if docURL != nil { autosave() }
    }

    private var saveTask: Task<Void, Never>?
    private func autosave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { self?.save() }
        }
    }

    /// 方向鍵微調這種要即時的改動：不等 0.3 秒、不取消正在畫的；畫完一張馬上用最新的再畫，一直到追上為止
    func setOptionsLive(_ kv: [String: JSONValue]) {
        guard doc != nil, !kv.isEmpty else { return }
        for (k, v) in kv { doc!.options[k] = v }
        if docURL != nil { autosave() }
        renderTask?.cancel()
        if liveRendering { liveAgain = true; return }
        liveRendering = true
        Task { [weak self] in
            guard let self else { return }
            repeat {
                self.liveAgain = false
                if let d = self.doc { await self.render(d) }
            } while self.liveAgain
            self.liveRendering = false
            self.liveStrip = false
        }
    }

    // ── 重畫（停手 0.3 秒後才畫，打字時不會一直重畫）─────────────────────
    // ── 拖動旋轉立體圖：一直送「最新的角度」請引擎畫快速預覽（上一張回來才送下一張，不排隊），
    //    一張約 0.05 秒，畫面跟著手轉；放開才正式畫（點擊區域、存檔）。和 SigmaPlot 拖著轉的感覺一樣
    private var rotPending: (elev: Double, azim: Double)?
    private var rotBusy = false
    private var rotActive = false

    func rotatePreview(elev: Double, azim: Double) {
        rotActive = true
        rotPending = (elev.rounded(), azim.rounded())
        if !rotBusy { pumpRotation() }
    }

    private func pumpRotation() {
        guard rotActive, let a = rotPending, var d = doc else { rotBusy = false; return }
        rotPending = nil
        rotBusy = true
        d.options["elev"] = .number(a.elev); d.options["azim"] = .number(a.azim)
        Task {
            if let plain = try? Engine.plain(d),
               let reply = try? await engine.request(["cmd": "render", "preview": true, "dpi": 150, "doc": plain]),
               let path = reply["png"] as? String, rotActive, let img = NSImage(contentsOfFile: path) {
                preview = img
            }
            pumpRotation()
        }
    }

    func endRotation(elev: Double, azim: Double) {
        rotActive = false                               // 還在畫的預覽回來也不用了：正式的那張會蓋上
        rotPending = nil
        setOptions(["elev": .number(elev.rounded()), "azim": .number(azim.rounded())])
    }

    func scheduleRender(immediate: Bool = false) {
        renderTask?.cancel()
        renderTask = Task { [weak self] in
            if !immediate { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard let self, !Task.isCancelled, let d = self.doc else { return }
            await self.render(d)
        }
    }

    private func render(_ d: Doc) async {
        busy = true; defer { busy = false }
        do {
            let reply = try await engine.request(["cmd": "render", "doc": try Engine.plain(d), "dpi": 220])
            guard !Task.isCancelled else { return }
            if let path = reply["png"] as? String, let img = NSImage(contentsOfFile: path) {
                preview = img
            }
            notes = reply["notes"] as? [String] ?? []
            if let raw = reply["hits"], let data = try? JSONSerialization.data(withJSONObject: L10n.translateReply(raw)),
               let hs = try? JSONDecoder().decode([Hit].self, from: data) { hits = hs } else { hits = [] }
            if let mm = reply["mm"] as? [Double], mm.count == 2 {
                let j = (d.options["journal"]?.string ?? "acs").uppercased()
                sizeText = String(format: "%.1f × %.1f mm · %@", mm[0], mm[1], j)
            }
            renderError = nil; renderDetail = nil
        } catch let e as EngineError {
            renderError = e.errorDescription; renderDetail = e.detail
        } catch {
            renderError = error.localizedDescription; renderDetail = nil
        }
    }

    // ── 匯出、匯入、貼上 ───────────────────────────────────────────────
    func export(formats: [String]) async {
        guard let d = doc else { return }
        // 單張圖：問要存到哪裡、叫什麼名字（記住上次的資料夾）
        let base = d.name.hasPrefix(Store.untitled) ? String(d.name.dropFirst(Store.untitled.count)) : d.name
        let panel = NSSavePanel()
        panel.nameFieldStringValue = base.replacingOccurrences(of: "/", with: "／")
        panel.canCreateDirectories = true
        panel.message = T("匯出") + " " + formats.map { $0.uppercased() }.joined(separator: " + ")
        try? FileManager.default.createDirectory(at: DataDir.exports, withIntermediateDirectories: true)
        panel.directoryURL = UserDefaults.standard.url(forKey: "lastExportDir") ?? DataDir.exports
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        let folder = picked.deletingLastPathComponent()
        UserDefaults.standard.set(folder, forKey: "lastExportDir")
        do {
            let name = picked.deletingPathExtension().lastPathComponent
            let reply = try await engine.request(["cmd": "export", "doc": try Engine.plain(d), "name": name, "formats": formats,
                                                  "folder": folder.path])
            let files = (reply["files"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
            toast = Toast(text: T("已匯出 \(files.map { $0.lastPathComponent }.joined(separator: L10n.comma))"),
                          actionTitle: T("在 Finder 中顯示"), files: files)
        } catch { message = T("匯出失敗：\(error.localizedDescription)") }
    }

    /// 讀檔或剪貼簿，回傳原始表格（第一列可能是欄名）
    func readTable(file: URL? = nil, text: String? = nil) async -> TableData? {
        do {
            let req: [String: Any] = file != nil ? ["cmd": "import", "path": file!.path] : ["cmd": "parse", "text": text ?? ""]
            let reply = try await engine.request(req)
            pendingLinescan = reply["linescan"] as? [String: Any]     // EDAX 線掃：照片、掃描線位置（表格放好後再套用）
            return TableData(columns: reply["columns"] as? [String] ?? [], rows: reply["rows"] as? [[String]] ?? [])
        } catch { message = T("讀不到數據：\(error.localizedDescription)"); return nil }
    }

    // ── 識圖 ─────────────────────────────────────────────────────
    /// 框選螢幕上的一塊（例如 Excel 的表格）；Pearlite 先藏起來，才不會擋住
    func captureScreen() async -> URL? {
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            message = T("請在「系統設定 › 隱私權與安全性 › 螢幕錄製」允許 Pearlite；或用 ⌃⇧⌘4 截圖後按「貼上」")
            return nil
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pearlite-snip-\(UUID().uuidString).png")
        NSApp.hide(nil)
        try? await Task.sleep(for: .milliseconds(250))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", url.path]
        do { try p.run() } catch { NSApp.unhide(nil); message = T("截圖失敗"); return nil }
        await Task.detached { p.waitUntilExit() }.value
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil      // 按 Esc 取消就沒有檔案
    }

    /// 匯入新數據後，原本範例的固定座標軸範圍多半不對：改回自動
    func autoRanges() {
        guard doc != nil else { return }
        for k in ["xlim", "ylim", "ylim_right"] where doc!.options[k] != nil && doc!.options[k] != .null {
            doc!.options[k] = .null
        }
    }

    /// 剪貼簿裡的圖片存成暫存 PNG
    func clipboardImageFile() -> URL? {
        guard let img = NSImage(pasteboard: NSPasteboard.general), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pearlite-paste-\(UUID().uuidString).png")
        return (try? png.write(to: url)) != nil ? url : nil
    }

    /// 識圖：用設定裡選的辨識方式（OCR.swift）；文字照原圖輸出，簡繁都不轉換
    func recognize(_ url: URL) async -> TableData? {
        ocrBusy = true; ocrSlow = false
        let slow = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { ocrSlow = OCRSource.current == .builtin } }
        defer { slow.cancel(); ocrBusy = false; ocrSlow = false; try? FileManager.default.removeItem(at: url) }
        do { return try await readTablePicture(url) } catch let e as EngineError {
            message = e.errorDescription ?? T("辨識失敗"); return nil
        } catch {
            message = T("辨識失敗：\(error.localizedDescription)"); return nil
        }
    }

    // ── 進階：直接跑 Python 範本程式 ───────────────────────────────────────
    /// 範本程式放在資料夾的 Templates：第一次打開時從 App 裡複製一份出來，之後隨使用者改
    static func templatesFolder() -> URL {
        let dir = DataDir.root.appendingPathComponent("Templates", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: DataDir.root, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: Engine.base.appendingPathComponent("templates"), to: dir)
        }
        return dir
    }

    func runScript(_ url: URL) async {
        let p = Process()
        p.executableURL = Engine.python
        p.arguments = [url.path]
        p.currentDirectoryURL = url.deletingLastPathComponent()
        p.environment = Engine.environment().merging(["PYTHONPATH": Engine.base.path, "PEARLITE_OUTPUT": DataDir.exports.path]) { $1 }
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { message = T("無法執行範本程式：\(error.localizedDescription)"); return }
        busy = true
        let data = await Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }.value
        p.waitUntilExit()
        busy = false
        let out = String(decoding: data, as: UTF8.self)
        if p.terminationStatus == 0 {
            if let line = out.split(separator: "\n").last(where: { $0.hasPrefix("已輸出 ") }),
               let name = line.dropFirst(4).split(separator: "（").first {
                NSWorkspace.shared.open(DataDir.exports.appendingPathComponent("\(name).png"))
            } else { message = T("已輸出到匯出資料夾") }
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(out, forType: .string)
            message = T("\(url.lastPathComponent) 執行失敗，錯誤訊息已複製")
        }
    }
}
