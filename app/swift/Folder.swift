// Pearlite 2：工作區第三步——專案連結一個資料夾（例如 2017-3-22）。
// 列出裡面的照片、EDAX 線掃、其他數據，標出哪些已經做成圖、哪些還沒用；點一下做成圖（照片自動找比例、加比例尺；
// EDAX 的 .csv 直接變成線掃），也可以全部一起做、把一張照片的樣子套到全部。
// Pearlite 只讀：原檔不搬不改；做好的圖記得來源和當時的修改時間，原檔改過了可以重新讀取。
import AppKit
import ImageIO
import SwiftUI

struct FolderItem: Identifiable, Hashable {
    enum Kind { case photo, edax, data }
    let url: URL
    let rel: String                 // 相對於資料夾的路徑（顯示用）
    let kind: Kind
    var image: URL? = nil           // EDAX：同名的照片
    var id: String { url.path }
}

extension Store {
    static let photoExts: Set<String> = ["tif", "tiff", "png", "jpg", "jpeg", "bmp"]
    static let dataExts: Set<String> = ["csv", "xlsx", "xls", "txt", "dat"]

    /// 列出資料夾裡的東西（往下三層；隱藏檔、儀器的資訊檔不列）
    func scanFolder(_ root: URL) -> [FolderItem] {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [URL] = []
        for case let u as URL in en {
            if en.level > 3 { en.skipDescendants(); continue }
            if (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { files.append(u) }
        }
        let byStem = Dictionary(grouping: files) { $0.deletingPathExtension().path }
        var out: [FolderItem] = [], paired = Set<String>()
        func rel(_ u: URL) -> String { String(u.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
        for u in files where u.pathExtension.lowercased() == "csv" && Store.isEDAX(u) {
            let img = byStem[u.deletingPathExtension().path]?.first { Store.photoExts.contains($0.pathExtension.lowercased()) }
            if let img { paired.insert(img.path) }
            out.append(FolderItem(url: u, rel: rel(u), kind: .edax, image: img))
        }
        for u in files {
            let ext = u.pathExtension.lowercased()
            if Store.photoExts.contains(ext), !paired.contains(u.path) {
                out.append(FolderItem(url: u, rel: rel(u), kind: .photo))
            } else if Store.dataExts.contains(ext), !(ext == "csv" && Store.isEDAX(u)) {
                // 照片旁邊的同名 .txt 是儀器的資訊檔（倍率、每像素大小），不算數據
                let sibs = byStem[u.deletingPathExtension().path] ?? []
                if ext == "txt", sibs.contains(where: { Store.photoExts.contains($0.pathExtension.lowercased()) || $0.pathExtension.lowercased() == "csv" }) { continue }
                out.append(FolderItem(url: u, rel: rel(u), kind: .data))
            }
        }
        return out.sorted { $0.rel.localizedStandardCompare($1.rel) == .orderedAscending }
    }

    /// 專案素材資料夾裡的照片（拼版選圖用；20 秒內不重掃）
    func folderPhotos(_ path: String) -> [FolderItem] {
        if let c = folderCache[path], Date().timeIntervalSince(c.0) < 20 { return c.1 }
        let items = scanFolder(URL(fileURLWithPath: path)).filter { $0.kind == .photo }
        folderCache[path] = (Date(), items)
        return items
    }

    static func isEDAX(_ u: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: u) else { return false }
        defer { try? h.close() }
        let head = String(decoding: (try? h.read(upToCount: 40)) ?? Data(), as: UTF8.self)
        return head.contains("LScanVer")
    }

    static func mtime(_ u: URL) -> Double {
        (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
    }

    /// 用這個原始檔做的圖
    func docs(fromSource u: URL) -> [URL] { (docSources[u.path] ?? []).filter { FileManager.default.fileExists(atPath: $0.path) } }

    /// 原檔在做圖之後改過了
    func sourceChanged(_ u: URL, _ doc: URL) -> Bool { Store.mtime(u) > (docSourceMtime[doc] ?? 0) + 1 }

    /// 新的一張圖存進圖庫（名字重複就加編號）
    @discardableResult
    func writeNewDoc(_ d: Doc) -> URL? {
        var d = d
        if d.id == nil { d.id = UUID().uuidString }
        let url = uniqueURL(for: d.name.replacingOccurrences(of: "/", with: "／"))
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(d), (try? data.write(to: url)) != nil else { return nil }
        return url
    }

    /// 照片的比例從哪裡來（不打擾、不跳畫面）：照片資訊 → 檔名的倍率 → 照片上原本的比例尺（文字辨識）；都沒有就先不加比例尺
    func scaleOptions(forPhoto rel: String) async -> (kv: [String: JSONValue], ok: Bool) {
        guard let reply = try? await engine.request(["cmd": "photo_meta", "path": rel]),
              let data = try? JSONSerialization.data(withJSONObject: reply),
              let m = try? JSONDecoder().decode(PhotoMeta.self, from: data) else { return ([:], false) }
        if let v = m.nm, v > 0 { return ([:], true) }
        if let mag = m.mag_name {
            return (["scale_src": .string("mag"), "mag": .number(Double(mag)),
                     "ref_mm": .number(UserDefaults.standard.object(forKey: "lastRefMM") as? Double ?? 127)], true)
        }
        if let bar = m.bar, let label = await readBarLabel(m, bar, path: rel), bar[2] > bar[0] {
            let nm = label / Double(bar[2] - bar[0])
            return (["nm": .number((nm * 1e4).rounded() / 1e4), "scale_src": .string("measure")], true)
        }
        return (["scalebar": .bool(false)], false)
    }

    /// 照片做成一張「照片」圖：複製一份（連同儀器資訊檔）、找比例、加比例尺、記住來源
    func makePhotoDoc(_ item: FolderItem, style: [String: JSONValue] = [:]) async -> URL? {
        guard var d = specs.first(where: { $0.id == "photo" })?.defaults, let rel = importPhoto(item.url) else { return nil }
        d.id = UUID().uuidString
        d.name = item.url.deletingPathExtension().lastPathComponent
        d.options["photo"] = .string(rel)
        let sc = await scaleOptions(forPhoto: rel)
        for (k, v) in sc.kv { d.options[k] = v }
        for (k, v) in style { d.options[k] = v }
        d.options["source"] = .string(item.url.path)
        d.options["source_mtime"] = .number(Store.mtime(item.url))
        return writeNewDoc(d)
    }

    /// EDAX 線掃（.csv）做成一張線掃圖：數據、同名照片、掃描線位置、自動分區
    func makeLinescanDoc(_ item: FolderItem) async -> URL? {
        guard var d = specs.first(where: { $0.id == "linescan" })?.defaults,
              let reply = try? await engine.request(["cmd": "import", "path": item.url.path]),
              let cols = reply["columns"] as? [String], let rows = reply["rows"] as? [[String]], cols.count >= 2 else { return nil }
        d.id = UUID().uuidString
        let stem = item.url.deletingPathExtension().lastPathComponent
        d.name = stem.count <= 3 ? "\(item.url.deletingLastPathComponent().lastPathComponent) \(stem)" : stem
        let body = rows.first.map { r in Double(r.first ?? "") == nil } == true ? Array(rows.dropFirst()) : rows   // 第一列是欄名
        let head = rows.first.map { r in Double(r.first ?? "") == nil } == true ? rows[0] : cols
        d.tables = ["default:profile": TableData(columns: ["x"] + head.dropFirst(), rows: body)]
        d.options["xlim"] = .null
        d.options["photo"] = .null
        if let info = reply["linescan"] as? [String: Any], let img = info["image"] as? String,
           let rel = importPhoto(URL(fileURLWithPath: img)),
           let s = info["start"] as? [Double], let e = info["end"] as? [Double], let r = info["res"] as? [Double],
           s.count == 2, e.count == 2, r.count == 2, r[0] > 0, r[1] > 0 {
            d.options["photo"] = .string(rel)
            d.options["scan"] = .array([s[0] / r[0], s[1] / r[1], e[0] / r[0], e[1] / r[1]].map { .number(($0 * 1e5).rounded() / 1e5) })
            d.options["scan_exact"] = .bool(true)
            d.options["curve_h"] = .null
        }
        if let plain = try? Engine.plain(d), let ar = try? await engine.request(["cmd": "autofill", "doc": plain, "table": "regions"]),
           let rc = ar["columns"] as? [String], let rr = ar["rows"] as? [[String]], !rr.isEmpty {
            d.tables["default:regions"] = TableData(columns: rc, rows: rr)
        }
        d.options["source"] = .string(item.url.path)
        d.options["source_mtime"] = .number(Store.mtime(item.url))
        return writeNewDoc(d)
    }

    /// 原檔改過了：重新讀取（照片換成新的複本；線掃換數據和照片，區域、樣子都留著）
    func rereadSource(_ item: FolderItem, doc u: URL) async {
        guard var d = loadDoc(u) else { return }
        if item.kind == .photo {
            guard let rel = importPhoto(item.url) else { return }
            d.options["photo"] = .string(rel)
        } else if item.kind == .edax, let tmp = await makeLinescanDoc(item), let fresh = loadDoc(tmp) {
            d.tables["default:profile"] = fresh.tables["default:profile"]
            for k in ["photo", "scan", "scan_exact"] { d.options[k] = fresh.options[k] }
            try? FileManager.default.trashItem(at: tmp, resultingItemURL: nil)
        }
        d.options["source_mtime"] = .number(Store.mtime(item.url))
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(d) { try? data.write(to: u) }
        thumbs.removeAll()
        reloadMyDocs()
        autoExportAfterSave(u)
        message = T("已重新讀取「\(item.url.lastPathComponent)」")
    }

    /// 把一張照片圖的樣子（比例尺樣式、裁切比例、期刊、標註粗細大小…）套到這個資料夾做的所有照片圖
    /// （像 Prism 的 Magic：用一張當範本，其他跟著變；照片、裁切範圍、標註、比例本身不動）
    func applyPhotoStyle(from model: URL, to docs: [URL]) {
        guard let m = loadDoc(model), let spec = specs.first(where: { $0.id == "photo" }) else { return }
        let keep: Set<String> = ["photo", "crop", "marks", "tag", "scale_src", "mag", "hfw_um", "nm", "sb_nm", "ref_mm", "crop_mag", "crop_fw",
                                 "source", "source_mtime"]
        let keys = Set(spec.options.map(\.key) + ["mark_lw", "mark_size", "mark_color", "sb_pos", "sb_color", "sb_label", "sb_box"]).subtracting(keep)
        var n = 0
        var changed: [URL] = []
        for u in docs where u != model {
            let ok = Store.editJSONFile(u) { obj in
                guard var o = obj["options"] as? [String: Any], (obj["template"] as? String) == "photo" else { return false }
                for k in keys {
                    if let v = m.options[k], v != .null, let pv = (try? Engine.plain([v]) as? [Any])?.first { o[k] = pv } else { o.removeValue(forKey: k) }
                }
                obj["options"] = o
                return true
            }
            if ok { n += 1; changed.append(u) }
        }
        autoExportAfterSave(changed)
        thumbs.removeAll()
        message = T("已將「\(model.pearliteName)」的樣式套用到 \(n) 張照片")
    }

    /// 連結（或換）資料夾：換的時候，用舊資料夾做的圖改記新位置（同樣的相對路徑），已用的標記不會掉
    func linkFolder(_ new: URL) {
        let old = project?.folder
        if let old, old != new.path {
            for (src, urls) in docSources where src.hasPrefix(old + "/") {
                let moved = new.path + String(src.dropFirst(old.count))
                for u in urls {
                    Store.editJSONFile(u, keepDate: true) { obj in
                        guard var o = obj["options"] as? [String: Any] else { return false }
                        o["source"] = moved
                        obj["options"] = o
                        return true
                    }
                }
            }
            reloadMyDocs()
        }
        updateProject { $0.folder = new.path }
    }

    static func pickFolder(_ done: (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = T("選擇放照片和數據的資料夾（Pearlite 不會修改裡面的檔案）")
        if panel.runModal() == .OK, let u = panel.url { done(u) }
    }

    /// 資料夾清單的小縮圖（只讀一張小的，很快）
    func fileThumb(_ u: URL) -> NSImage? {
        let key = "f|" + u.path + "|\(Int(Store.mtime(u)))"
        if let im = thumbs[key] { return im }
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 120] as CFDictionary) else { return nil }
        let im = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        thumbs[key] = im
        return im
    }
}

struct FileThumb: View {
    let url: URL
    var height: CGFloat = 34
    @EnvironmentObject var store: Store
    @State private var img: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05))
            if let img { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .task(id: url) { img = store.fileThumb(url) }
    }
}
