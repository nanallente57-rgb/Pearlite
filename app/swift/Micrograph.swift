// Pearlite 2：照片＋比例尺（SEM／TEM／光學照片）。
// 比例（每像素幾 nm）：先讀照片裡的資訊（引擎），讀不到就用 macOS 內建的文字辨識（Vision，離線）讀照片上原本的比例尺，
// 再不行就在畫布上量：拖一條線蓋住原本的比例尺、打它的長度。裁切：切掉下方資訊列、裁成標準比例，畫布上可以移動裁切框。
// 比例尺本身（長度、顏色、位置、底框）在成品圖上點它來改，拖它可以換到四個角。
import AppKit
import SwiftUI
import Vision

/// 引擎讀到的照片資訊
struct PhotoMeta: Codable, Equatable {
    let w: Int, h: Int
    let nm: Double?             // 每像素幾 nm（照片裡的資訊）
    let source: String?         // 從哪裡讀到（FEI／Thermo、Zeiss…）
    let scan_h: Int?            // 資訊列從第幾列開始（以上才是照片）
    let bar: [Int]?             // 照片上原本的比例尺 [x0, y, x1, 粗細]
    let content: [Int]?         // 去掉資訊列和黑邊後，照片內容的範圍 [x0, y0, x1, y1]
    let mag_name: Int?          // 檔名裡寫的倍率（例如 10-1000X-1.jpg）
    let mag: Double?            // 儀器記的倍率（Hitachi、JEOL、Zeiss）
}

enum MicroMode: String { case crop, measure, marks }

extension Store {
    var isMicrograph: Bool { spec?.photo?.role == "micrograph" }

    var photoMetaCached: PhotoMeta? { photoPath.flatMap { PhotoCache.meta[$0] } }

    func loadPhotoMeta() async -> PhotoMeta? {
        guard let p = photoPath else { return nil }
        if let m = PhotoCache.meta[p] { return m }
        guard let reply = try? await engine.request(["cmd": "photo_meta", "path": p]),
              let data = try? JSONSerialization.data(withJSONObject: reply),
              let m = try? JSONDecoder().decode(PhotoMeta.self, from: data) else { return nil }
        PhotoCache.meta[p] = m
        return m
    }

    /// 每像素幾 nm、從哪裡來（自己量的優先）
    /// 比例從哪裡來：照片資訊／放大倍率／視野寬／自己量的（沒選過：有照片資訊就用，沒有就是自己量）
    var scaleSource: String {
        let s = currentChoice("scale_src")
        if ["meta", "mag", "hfw", "measure"].contains(s), !(s == "meta" && photoMetaCached?.nm == nil) { return s }
        return photoMetaCached?.nm != nil ? "meta" : "measure"
    }

    /// 1× 時的視野寬（mm）：放大倍率換算用（SEM 傳統上照 4×5 吋照片寬 127 mm）
    var refMM: Double { doc?.options["ref_mm"]?.number ?? spec?.photo?.refMM ?? 127 }

    /// 這張照片自己的倍率（整張寬）：打的倍率 → 儀器記的 → 檔名寫的（和引擎 photo_mag 一樣）
    func photoMag(_ m: PhotoMeta) -> Double? {
        if scaleSource == "mag", let v = doc?.options["mag"]?.number, v > 0 { return v }
        if let v = m.mag, v > 0 { return v }
        return m.mag_name.map(Double.init)
    }

    /// 每像素幾 nm、從哪裡來（和引擎 photo_scale 一樣）
    var pixelScale: (nm: Double, source: String)? {
        guard let m = photoMetaCached else { return nil }
        let W = Double(m.w)
        switch scaleSource {
        case "mag":
            guard let mag = doc?.options["mag"]?.number, mag > 0 else { return nil }
            return (refMM * 1e6 / (mag * W), T("放大倍率 \(String(format: "%g", mag))×"))
        case "hfw":
            guard let f = doc?.options["hfw_um"]?.number, f > 0 else { return nil }
            return (f * 1e3 / W, T("視野寬 \(String(format: "%g", f)) μm"))
        case "measure":
            guard let v = doc?.options["nm"]?.number, v > 0 else { return nil }
            return (v, T("手動量測"))
        default:
            guard let v = m.nm, v > 0 else { return nil }
            return (v, m.source ?? T("照片資訊"))
        }
    }

    /// 自己存的儀器：名字 → 1× 視野寬（mm）
    static var instruments: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "instruments") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "instruments") }
    }

    /// 用到的範圍（原圖像素）：和引擎的 _crop_px 一樣
    func cropRect(_ m: PhotoMeta) -> CGRect {
        let W = CGFloat(m.w), H = CGFloat(m.h)
        if case .array(let a)? = doc?.options["crop"], a.count == 4 {
            let v = a.compactMap(\.number).map { CGFloat($0) }
            if v.count == 4 {
                let x0 = max(0, min(v[0], v[2]) * W), x1 = min(W, max(v[0], v[2]) * W)
                let y0 = max(0, min(v[1], v[3]) * H), y1 = min(H, max(v[1], v[3]) * H)
                if x1 - x0 > 8, y1 - y0 > 8 { return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }
            }
        }
        let c = m.content ?? [0, 0, m.w, m.scan_h ?? m.h]
        var r = CGRect(x: CGFloat(c[0]), y: CGFloat(c[1]), width: CGFloat(c[2] - c[0]), height: CGFloat(c[3] - c[1]))
        if let want = aspectValue {
            if r.height / r.width > want {
                let nh = r.width * want; r.origin.y += (r.height - nh) / 2; r.size.height = nh
            } else {
                let nw = r.height / want; r.origin.x += (r.width - nw) / 2; r.size.width = nw
            }
        }
        return r
    }

    /// 選的比例（高÷寬）；原始＝nil
    var aspectValue: CGFloat? {
        let s = currentChoice("aspect_ratio")
        let p = s.split(separator: ":").compactMap { Double(String($0).prefix { "0123456789.".contains($0) }) }
        return p.count == 2 && p[0] > 0 ? CGFloat(p[1] / p[0]) : nil
    }

    func setCrop(_ r: CGRect, _ m: PhotoMeta, live: Bool = false) {
        let f = { (v: CGFloat) in JSONValue.number((Double(v) * 1e5).rounded() / 1e5) }
        let kv: [String: JSONValue] = ["crop": .array([f(r.minX / CGFloat(m.w)), f(r.minY / CGFloat(m.h)),
                                                      f(r.maxX / CGFloat(m.w)), f(r.maxY / CGFloat(m.h))])]
        live ? setOptionsLive(kv) : setOptions(kv)
    }

    /// 比例尺自動的長度（nm）：1／2／5 的整數、不超過照片寬的 22%（和引擎一樣）
    func autoBarNm() -> Double? {
        guard let m = photoMetaCached, let s = pixelScale else { return nil }
        let w = Double(cropRect(m).width) * s.nm
        return Store.niceLengths.filter { $0 <= 0.22 * w }.last ?? Store.niceLengths.first
    }

    static let aspectChoices: [(String, String)] = [("orig", T("原始 ")), ("1:1", "1:1"), ("5:4", "5:4"), ("4:3", "4:3"), ("3:2", "3:2"),
                                                    ("16:9", "16:9"), ("4:5", T("4:5（直）")), ("3:4", T("3:4（直）")), ("2:3", T("2:3（直）"))]

    static let niceLengths: [Double] = (-2...7).flatMap { e in [1.0, 2, 5].map { $0 * pow(10, Double(e)) } }

    static func lengthText(_ nm: Double) -> String {
        if nm >= 1e6 { return String(format: "%g mm", nm / 1e6) }
        if nm >= 1e3 { return String(format: "%g μm", nm / 1e3) }
        return String(format: "%g nm", nm)
    }

    /// 「5.00 µm」「500nm」→ nm（文字辨識常把 µ 讀成 u；SEM 的比例尺不會是 pm，讀成 pm 多半是 µm）
    nonisolated static func parseLength(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: ",", with: ".")
        guard let r = t.range(of: #"(\d+(?:\.\d+)?)\s*(nm|µm|μm|um|mm|pm)"#, options: .regularExpression) else { return nil }
        let part = String(t[r])
        guard let num = Double(part.prefix { "0123456789.".contains($0) }) else { return nil }
        let unit = part.drop { "0123456789. ".contains($0) }
        switch unit {
        case "nm": return num
        case "mm": return num * 1e6
        default: return num * 1e3                       // µm、μm、um、pm（誤讀）
        }
    }

    /// 加照片（照片＋比例尺）：複製進 Pearlite（連同 Hitachi／JEOL 的同名 .txt），讀資訊；
    /// 沒有比例就讀照片上原本的比例尺，再不行就打開「量比例尺」
    func addMicrograph(_ url: URL) {
        guard let key = spec?.photo?.key, let rel = importPhoto(url) else { return }
        for ext in ["txt", "TXT"] {                     // 同名的資訊檔一起帶走（檔名前面同一個編號，引擎才找得到）
            let side = url.deletingPathExtension().appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: side.path) {
                let dest = Store.photoURL(rel).deletingPathExtension().appendingPathExtension(ext)
                try? FileManager.default.copyItem(at: side, to: dest)
                break
            }
        }
        setOptions([key: .string(rel), "crop": .null, "nm": .null, "sb_nm": .null, "scale_src": .null, "mag": .null, "hfw_um": .null, "crop_fw": .null])
        Task { await calibrate(announce: true) }
    }

    /// 自動找比例：照片資訊 → 照片上原本的比例尺（文字辨識）→ 都沒有就請他量
    func calibrate(announce: Bool) async {
        guard let m = await loadPhotoMeta() else { return }
        objectWillChange.send()
        let cut = m.scan_h.map { _ in T("。已排除下方資訊列") } ?? ""
        if let v = m.nm, v > 0 {
            if announce { message = T("讀到\(m.source ?? T("照片資訊"))：每像素 \(String(format: "%.3g", v)) nm\(cut)") }
            return
        }
        if let mag = m.mag_name, doc?.options["mag"]?.number == nil {
            setOptions(["scale_src": .string("mag"), "mag": .number(Double(mag)),
                        "ref_mm": .number(UserDefaults.standard.object(forKey: "lastRefMM") as? Double ?? refMM)])
            let inst = Store.instruments.first { abs($0.value - refMM) < 1e-6 }?.key ?? T("SEM 標準（127 mm）")
            message = T("依檔名的 \(mag)× 和「\(inst)」換算比例\(cut)")
            return
        }
        if let bar = m.bar, let label = await readBarLabel(m, bar), bar[2] > bar[0] {
            let nm = label / Double(bar[2] - bar[0])
            setOptions(["nm": .number((nm * 1e4).rounded() / 1e4), "scale_src": .string("measure")])
            message = T("已讀取照片上的比例尺：\(Store.lengthText(label))，每像素 \(String(format: "%.3g", nm)) nm\(cut)")
            return
        }
        microMode = .measure
        photoEditing = true
        message = T("照片裡沒有比例資訊：拖一條線蓋住照片上原本的比例尺，再打它的長度")
    }

    /// 用 macOS 內建的文字辨識（離線）讀原本比例尺旁邊的字
    func readBarLabel(_ m: PhotoMeta, _ bar: [Int], path: String? = nil) async -> Double? {
        guard let p = path ?? photoPath, bar.count >= 4 else { return nil }
        let url = Store.photoURL(p)
        let len = bar[2] - bar[0]
        let padX = max(40, len * 6 / 10), padY = max(48, m.h / 22)
        let region = CGRect(x: max(0, bar[0] - padX), y: max(0, bar[1] - padY),
                            width: min(m.w, bar[2] + padX) - max(0, bar[0] - padX),
                            height: min(m.h, bar[1] + bar[3] + padY) - max(0, bar[1] - padY))
        let barCenter = CGPoint(x: Double(bar[0] + bar[2]) / 2 - region.minX, y: Double(bar[1]) - region.minY)
        return await Task.detached(priority: .userInitiated) { () -> Double? in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let crop = cg.cropping(to: region) else { return nil }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: crop).perform([req])
            // 離原本比例尺最近、讀得出長度的那一段字
            let W = Double(crop.width), H = Double(crop.height)
            let found: [(Double, Double)] = (req.results ?? []).compactMap { obs in
                guard let s = obs.topCandidates(1).first?.string, let v = Store.parseLength(s) else { return nil }
                let b = obs.boundingBox
                let c = CGPoint(x: b.midX * W, y: (1 - b.midY) * H)
                return (v, hypot(c.x - barCenter.x, c.y - barCenter.y))
            }
            return found.min { $0.1 < $1.1 }?.0
        }.value
    }
}

// ── 設定面板「數據」裡的照片：縮圖（看得到裁切框）、比例從哪裡來、裁切／量比例尺 ─────────────
struct MicroBlock: View {
    let spec: PhotoSpec
    @EnvironmentObject var store: Store
    @State private var meta: PhotoMeta?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(spec.title).font(.subheadline.weight(.medium))
                Spacer()
                Button(T("換一張…")) { Store.pickPhoto { store.addMicrograph($0) } }
                Button { withAnimation(.snappy(duration: 0.3)) { store.removePhoto() } } label: {
                    Image(systemName: "xmark.circle.fill").font(.body)
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("移除照片"))
            }
            .controlSize(.small)
            if let img = store.photoImage(), let m = meta ?? store.photoMetaCached {
                // 縮圖固定大小（照照片比例算，最高 150、最寬 290）：面板重新排版時不會被擠窄又撐開
                let th = min(150, 290 * CGFloat(m.h) / CGFloat(max(m.w, 1)))
                Button { store.microMode = .crop; store.photoEditing = true } label: {
                    Image(nsImage: img).resizable().interpolation(.medium)
                        .frame(width: th * CGFloat(m.w) / CGFloat(max(m.h, 1)), height: th)
                        .overlay { CropOverlay(meta: m, crop: store.cropRect(m), handles: false) }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(T("在畫布上調整裁切範圍"))
                ScaleSourceRows(meta: m)
                HStack(spacing: 8) {
                    Button { store.microMode = .crop; store.photoEditing = true } label: { Label(T("裁切…"), systemImage: "crop").lineLimit(1) }
                    Button { store.microMode = .measure; store.photoEditing = true } label: { Label(T("量比例尺…"), systemImage: "ruler").lineLimit(1) }
                    Button { store.microMode = .marks; store.photoEditing = true } label: {
                        Label(store.markCount > 0 ? T("標註（\(store.markCount)）…") : T("標註…"), systemImage: "scribble.variable").lineLimit(1)
                    }
                    .help(T("在照片上標出點掃描、線掃描、面掃描的位置，以及物相、裂紋、分界線和層厚。"))
                    Spacer(minLength: 0)
                }
                .controlSize(.small)
                HStack(spacing: 6) {
                    Text(T("角落文字")).foregroundStyle(.secondary)
                    AccentField(text: store.optionText("tag"), prompt: T("例如 Ni、HAADF"))
                }
                .font(.callout)
                .help(T("寫在照片右上角（面掃的元素名、訊號種類）；顏色自動用照片裡最鮮豔的顏色"))
                if let h = m.scan_h {
                    Text(T("已排除下方的資訊列（第 \(h) 列以下）。"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else if store.photoPath != nil {
                ProgressView().controlSize(.small)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)     // 裡面任何東西一時要求變寬，都不會撐寬整個面板
        .task(id: store.photoPath) { meta = await store.loadPhotoMeta() }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// 裁切框：框外調暗，資訊列畫上斜線
struct CropOverlay: View {
    let meta: PhotoMeta
    let crop: CGRect            // 原圖像素
    var handles = false
    var line: (CGPoint, CGPoint)? = nil     // 量比例尺：畫一條線（原圖像素）
    var lineLabel: String? = nil

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / CGFloat(meta.w)
            let r = CGRect(x: crop.minX * k, y: crop.minY * k, width: crop.width * k, height: crop.height * k)
            if line == nil {
                var dim = Path(CGRect(origin: .zero, size: sz)); dim.addRect(r)
                ctx.fill(dim, with: .color(.black.opacity(0.45)), style: FillStyle(eoFill: true))
                ctx.stroke(Path(r), with: .color(.white), lineWidth: handles ? 1.5 : 1)
            }
            if let h = meta.scan_h {                      // 資訊列：斜線
                let top = CGFloat(h) * k
                var hatch = Path()
                var x: CGFloat = -sz.height
                while x < sz.width { hatch.move(to: CGPoint(x: x, y: sz.height)); hatch.addLine(to: CGPoint(x: x + (sz.height - top), y: top)); x += 8 }
                var c = ctx; c.clip(to: Path(CGRect(x: 0, y: top, width: sz.width, height: sz.height - top)))
                c.stroke(hatch, with: .color(.orange.opacity(0.55)), lineWidth: 1)
            }
            if handles, line == nil {
                for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] {
                    let b = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                    ctx.fill(Path(roundedRect: b, cornerRadius: 3), with: .color(.white))
                    ctx.stroke(Path(roundedRect: b, cornerRadius: 3), with: .color(.accentColor), lineWidth: 1.5)
                }
            }
            if let (a, b) = line {
                let pa = CGPoint(x: a.x * k, y: a.y * k), pb = CGPoint(x: b.x * k, y: b.y * k)
                var l = Path(); l.move(to: pa); l.addLine(to: pb)
                ctx.stroke(l, with: .color(.black.opacity(0.4)), lineWidth: 4)
                ctx.stroke(l, with: .color(.accentColor), lineWidth: 2)
                for p in [pa, pb] {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.white))
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.accentColor), lineWidth: 2)
                }
                if let lineLabel {
                    let txt = ctx.resolve(Text(lineLabel).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white))
                    let ts = txt.measure(in: CGSize(width: 240, height: 40))
                    let mid = CGPoint(x: (pa.x + pb.x) / 2, y: min(pa.y, pb.y) - 16)
                    let bg = CGRect(x: mid.x - ts.width / 2 - 6, y: mid.y - ts.height / 2 - 2, width: ts.width + 12, height: ts.height + 4)
                    ctx.fill(Path(roundedRect: bg, cornerRadius: bg.height / 2), with: .color(.accentColor))
                    ctx.draw(txt, at: mid)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// ── 比例從哪裡來：照片資訊／放大倍率／視野寬／自己量的 ─────────────────────────────
struct ScaleSourceRows: View {
    let meta: PhotoMeta
    @EnvironmentObject var store: Store
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        let src = store.scaleSource
        let scale = store.pixelScale
        // 高度固定：切換來源時這一塊不變高變矮（面板的列一改高度，系統會做縮放動畫，縮圖跟著被擠窄又撐寬）
        VStack(alignment: .leading, spacing: 6) {
            if L10n.lang == "en" {
                sourceGrid(src)                             // 英文名字長，一排放不下：兩排兩個
            } else {
            Picker("", selection: Binding(get: { src }, set: { store.setOption("scale_src", .string($0)) })) {
                if meta.nm != nil { Text(T("照片資訊")).tag("meta") }
                Text(T("倍率")).tag("mag"); Text(T("視野寬")).tag("hfw"); Text(T("手動量測")).tag("measure")
            }
            .pickerStyle(.segmented).labelsHidden()
            // 四段的寬度剛好和面板一樣：換選項的那一下系統會短暫要求多幾 pt，整個設定面板就跟著變寬又縮回（抽搐）。
            // 外面包一層最小寬度 0 的框：它要多少都不會撐寬面板
            .frame(minWidth: 0, maxWidth: .infinity)
            .help(T("比例的來源：照片檔裡的資訊、放大倍率、視野寬，或量照片上原本的比例尺"))
            }
            HStack(spacing: 6) {                           // 第一排：要輸入的數字，或目前的比例
                switch src {
                case "mag":
                    NumberField(value: store.doc?.options["mag"]?.number, prompt: T("例如 5000"), width: 84) {
                        store.setOption("mag", $0.map { .number($0) } ?? .null)
                    }
                    Text("×")
                    Spacer(minLength: 4)
                    instrumentMenu
                case "hfw":
                    NumberField(value: store.doc?.options["hfw_um"]?.number, prompt: "HFW", width: 84) {
                        store.setOption("hfw_um", $0.map { .number($0) } ?? .null)
                    }
                    Text("μm").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                default:
                    if scale != nil {
                        Label(scaleText(scale), systemImage: "ruler").foregroundStyle(.secondary)
                    } else {
                        Label(T("還沒有比例"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Spacer(minLength: 0)
                }
            }
            .font(.callout).lineLimit(1)
            .frame(height: 22)
            Text(note(src, scale))                         // 第二排：說明（固定兩行高）
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if naming {
                HStack(spacing: 6) {
                    AccentField(text: $newName, prompt: T("儀器名稱（例如 SU8010）"))
                    Button(T("存")) { saveInstrument() }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(T("取消")) { naming = false }
                }
                .controlSize(.small)
            }
        }
    }

    /// 比例來源的四顆按鈕（兩排兩個），選中的和其他選中樣式一樣
    private func sourceGrid(_ src: String) -> some View {
        let items = (meta.nm != nil ? [("meta", T("照片資訊"))] : []) + [("mag", T("倍率")), ("hfw", T("視野寬")), ("measure", T("手動量測"))]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(items, id: \.0) { id, title in
                let on = src == id
                Button { store.setOption("scale_src", .string(id)) } label: {
                    Text(L10n.tr(title)).font(.callout).lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(on ? Theme.selectFill : Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(on ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                        .foregroundStyle(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func scaleText(_ s: (nm: Double, source: String)?) -> String {
        guard let s else { return "" }
        return T("每像素 \(String(format: "%.3g", s.nm)) nm，視野寬 \(String(format: "%.3g", s.nm * Double(meta.w) / 1e3)) μm")
    }

    private func note(_ src: String, _ s: (nm: Double, source: String)?) -> String {
        switch src {
        case "mag":
            return s == nil ? T("輸入放大倍率就會算出比例（照右邊選的儀器換算）。")
                            : T("\(scaleText(s))。倍率換算可能有誤差，資訊列有視野寬（HFW）時建議改用視野寬。")
        case "hfw":
            return s == nil ? T("輸入整張照片的寬（資訊列以上），資訊列上常寫成 HFW。")
                            : T("\(scaleText(s))。視野寬是整張照片（資訊列以上）的寬。")
        case "measure":
            return s == nil ? T("按「量比例尺…」，把線拖到照片上原本的比例尺上，輸入它的長度。")
                            : T("用照片上原本的比例尺量出來的；要重新量請按「量比例尺…」。")
        default:
            return T("比例讀自照片檔裡的資訊（\(s?.source ?? T("照片資訊"))）。")
        }
    }

    /// 儀器：SEM 標準（127 mm）、自己存的；也可以用這張照片校正
    private var instrumentMenu: some View {
        let ref = store.refMM
        let name = Store.instruments.first { abs($0.value - ref) < 1e-6 }?.key ?? (abs(ref - 127) < 1e-6 ? T("SEM 標準") : T("自訂"))
        return Menu {
            Button(T("SEM 標準（1× 視野寬 127 mm）")) { store.setRef(.number(127)) }
            let saved = Store.instruments.sorted { $0.key < $1.key }
            if !saved.isEmpty {
                Section(T("我的儀器")) {
                    ForEach(saved, id: \.key) { k, v in
                        Button("\(k)（\(String(format: "%.4g", v)) mm）") { store.setRef(.number(v)) }
                    }
                }
            }
            Divider()
            Button(T("用這張照片校正儀器…")) { calibrateHere() }
                .help(T("這張照片的比例已經知道（量過、或打了視野寬）又知道倍率時：算出這台儀器 1× 的視野寬，存起來以後用"))
        } label: { Text(name) }
        .menuStyle(.borderlessButton).fixedSize()
        .help(T("倍率要照哪台儀器換算（1× 時的視野寬）"))
    }

    /// 用已知的比例（量的、視野寬、照片資訊）和打的倍率，反算這台儀器 1× 的視野寬
    private func calibrateHere() {
        guard let mag = store.doc?.options["mag"]?.number, mag > 0 else {
            store.message = T("先輸入這張照片的倍率，再用「手動量測」或「視野寬」定好比例，然後校正"); return
        }
        var known: Double?
        if let v = store.doc?.options["nm"]?.number, v > 0 { known = v }
        else if let f = store.doc?.options["hfw_um"]?.number, f > 0 { known = f * 1e3 / Double(meta.w) }
        else if let v = meta.nm { known = v }
        guard let nm = known else { store.message = T("這張照片還沒有已知的比例：先量比例尺或打視野寬"); return }
        let ref = nm * mag * Double(meta.w) / 1e6
        store.setRef(.number((ref * 1e4).rounded() / 1e4)); store.setOption("scale_src", .string("mag"))
        naming = true; newName = ""
        store.message = T("這台儀器 1× 的視野寬是 \(String(format: "%.4g", ref)) mm，取個名字存起來就能重複使用")
    }

    private func saveInstrument() {
        var all = Store.instruments
        all[newName.trimmingCharacters(in: .whitespaces)] = store.refMM
        Store.instruments = all
        naming = false
        store.message = T("已存成儀器「\(newName)」")
    }
}

// ── 畫布上的調整：裁切（移動、拉角、選比例）、量比例尺（拖一條線＋打長度）────────────────
struct MicroEditor: View {
    @EnvironmentObject var store: Store
    @State private var meta: PhotoMeta?
    @State private var crop: CGRect?
    @State private var grab: Grab?
    @State private var origin: CGRect?
    @State private var a: CGPoint?                       // 量比例尺的線（原圖像素）
    @State private var b: CGPoint?
    @State private var lineGrab: Int?                    // 0＝起點、1＝終點、2＝整條、3＝重畫
    @State private var lineOrigin: (CGPoint, CGPoint)?
    @State private var lengthText = ""
    @State private var unit = "μm"
    @StateObject private var mk = MarkModel()            // 標註
    @FocusState private var focused: Bool

    private enum Grab { case move(CGPoint), corner(Int) }

    var body: some View {
        VStack(spacing: 12) {
            if let img = store.photoImage(), let m = meta {
                GeometryReader { geo in
                    let s = min(geo.size.width / CGFloat(m.w), geo.size.height / CGFloat(m.h))
                    let fit = CGSize(width: CGFloat(m.w) * s, height: CGFloat(m.h) * s)
                    Image(nsImage: img).resizable().interpolation(.high)
                        .frame(width: fit.width, height: fit.height)
                        .overlay {
                            if store.microMode == .crop, let crop {
                                CropOverlay(meta: m, crop: crop, handles: true)
                            } else if store.microMode == .measure, let a, let b {
                                CropOverlay(meta: m, crop: CGRect(x: 0, y: 0, width: m.w, height: m.h), line: (a, b),
                                            lineLabel: T("\(Int(hypot(b.x - a.x, b.y - a.y).rounded())) 像素"))
                            } else if store.microMode == .marks {
                                MarkOverlay(mk: mk, meta: m, k: s, nm: store.pixelScale?.nm)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(store.microMode == .crop ? cropDrag(k: s, m: m) : nil)
                        .gesture(store.microMode == .measure ? lineDrag(k: s, m: m) : nil)
                        .gesture(store.microMode == .marks ? DragGesture(minimumDistance: 0)
                            .onChanged { v in mk.dragChanged(v, k: s, m: m) }
                            .onEnded { v in
                                mk.dragEnded(v, k: s, m: m, store: store)
                                let t = mk.justCreated.flatMap { mk.marks[safe: $0]?.t } ?? ""
                                focused = !["text", "arrow", "box", "ellipse"].contains(t)     // 這幾種畫好就直接打字
                            }
                            : nil)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            toolbar
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .escape, .delete, .deleteForward, .return]) { press in key(press) }
        .onKeyPress(characters: CharacterSet(charactersIn: "\u{7F}\u{08}"), phases: .down) { _ in   // ⌫（Mac 鍵盤上的 delete）
            guard store.microMode == .marks else { return .ignored }
            if !mk.trace.isEmpty { mk.trace.removeLast() }
            else if mk.autoEdit != nil, let m = meta { mk.removeLastAnchor(m, store: store) }
            else { mk.remove(store) }
            return .handled
        }
        .task(id: store.photoPath) {
            meta = await store.loadPhotoMeta()
            reset()
            mk.load(store)
            focused = true
        }
        .onChange(of: store.photoEditing) { if !store.photoEditing { closeMarks() } }
        .onDisappear { closeMarks() }
        .onChange(of: store.currentChoice("aspect_ratio")) { if let m = meta { crop = store.cropRect(m) } }
    }

    /// 離開標註畫面：沒點完的分界線收起來、空的文字不要留
    private func closeMarks() {
        if let m = meta, !mk.trace.isEmpty { mk.finishTrace(store, m) }
        mk.deselect(store)
    }

    private func reset() {
        guard let m = meta else { return }
        crop = store.cropRect(m)
        if let bar = m.bar, bar.count >= 4 {                // 量比例尺：先放在照片上原本的比例尺上
            let y = CGFloat(bar[1]) + CGFloat(bar[3]) / 2
            a = CGPoint(x: bar[0], y: Int(y)); b = CGPoint(x: bar[2], y: Int(y))
        } else {
            let y = CGFloat(m.scan_h ?? m.h) * 0.9
            a = CGPoint(x: CGFloat(m.w) * 0.6, y: y); b = CGPoint(x: CGFloat(m.w) * 0.9, y: y)
        }
        if let s = store.pixelScale, let a, let b {
            let nmLen = s.nm * Double(hypot(b.x - a.x, b.y - a.y))
            unit = nmLen >= 1e6 ? "mm" : (nmLen >= 1e3 ? "μm" : "nm")
            let v = unit == "mm" ? nmLen / 1e6 : (unit == "μm" ? nmLen / 1e3 : nmLen)
            lengthText = String(format: "%.3g", v)
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("", selection: Binding(get: { store.microMode }, set: { store.microMode = $0 })) {
                    Text(T("裁切")).tag(MicroMode.crop); Text(T("量比例尺")).tag(MicroMode.measure); Text(T("標註")).tag(MicroMode.marks)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength: 8)
                Button(T("完成")) { store.photoEditing = false }.buttonStyle(.glassProminent)
            }
            // 這個模式的設定。三種模式都留一樣的高度（標註的三排），切換模式時照片不會跳動、變大變小
            VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if store.microMode == .crop {
                    Picker(T("比例"), selection: Binding(get: { store.currentChoice("aspect_ratio") }, set: { v in
                        store.setOptions(["aspect_ratio": .string(v), "crop": .null])
                    })) {
                        ForEach(Store.aspectChoices, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .fixedSize()
                    .help(T("原始比例或從中間裁成指定比例"))
                    HStack(spacing: 4) {
                        Text(T("裁成")).foregroundStyle(.secondary).fixedSize()
                        NumberField(value: store.doc?.options["crop_mag"]?.number, prompt: T("自由"), width: 64) { v in
                            store.setOptions(["crop_mag": v.map { .number($0) } ?? .null, "crop_fw": .null])
                            if let m = meta { applyFixed(m) }
                        }
                        Text("×").foregroundStyle(.secondary).fixedSize()
                        if let s = store.pixelScale, let c = crop, let m = meta {
                            let own = store.photoMag(m)
                            Text((own.map { T("原圖 \(Int($0.rounded()))×　") } ?? "") + T("視野寬 \(Store.lengthText(s.nm * Double(c.width)))"))
                                .foregroundStyle(.secondary).monospacedDigit().fixedSize()
                                .help(own == nil ? T("不知道原圖的倍率：照目前選的儀器（1× 視野寬 \(String(format: "%g", store.refMM)) mm）換算")
                                                 : T("依原圖的倍率換算框的大小"))
                        }
                    }
                    .help(T("打想要的倍率（例如從 500× 的照片裁出 1000× 的一塊）：框就固定成那個大小，拖它選位置。比例是打倍率來的就完全準；其他照目前選的儀器換算"))
                } else if store.microMode == .marks {
                    MarkToolbar(mk: mk, meta: meta, importLine: importScan, onDone: { mk.tool = .select; focused = true })
                } else {
                    AccentField(text: $lengthText, prompt: T("長度"), align: .right, width: 64, number: true)
                    Picker("", selection: $unit) { Text("nm").tag("nm"); Text("μm").tag("μm"); Text("mm").tag("mm") }
                        .labelsHidden().fixedSize()
                    Button(T("套用")) { applyMeasure() }.buttonStyle(.glass)
                        .disabled(Double(lengthText.trimmingCharacters(in: .whitespaces)) == nil)
                    Button(T("自動讀")) {
                        store.setOptions(["nm": .null, "scale_src": .null])   // 自己量的不要了，回到照片資訊／原本的比例尺
                        Task { await store.calibrate(announce: true); reset() }
                    }
                    .buttonStyle(.glass).help(T("不用自己量的：重新讀照片資訊、照片上原本的比例尺"))
                }
                Spacer(minLength: 0)
            }
            if store.microMode == .crop, let c = crop, c.width < 600 {
                Label(T("裁切範圍只有 \(Int(c.width)) 像素寬，印出來可能不夠清楚"),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
            }
            .frame(minHeight: 88, alignment: .topLeading)
            Text(store.microMode == .crop
                 ? T("拖動框來移動，拖四個角改大小；比例尺會自動跟著新的範圍")
                 : store.microMode == .marks
                 ? mk.tool.hint
                 : T("把線拖到照片上原本的比例尺上，輸入它的長度，再按「套用」"))
                .font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    /// 打了視野寬：框改成那個寬（高照比例或原本的比例），以目前框的中心為準
    private func applyFixed(_ m: PhotoMeta) {
        guard let s = store.pixelScale, let cur = crop else { return }
        var px = (store.doc?.options["crop_fw"]?.number ?? 0) * 1e3 / s.nm
        if let cm = store.doc?.options["crop_mag"]?.number, cm > 0 {   // 框寬＝原寬 × 原倍率 ÷ 目標倍率
            px = store.photoMag(m).map { Double(m.w) * $0 / cm } ?? store.refMM * 1e6 / (cm * s.nm)
        }
        guard px > 0 else { return }
        let c = m.content ?? [0, 0, m.w, m.scan_h ?? m.h]
        let area = CGRect(x: CGFloat(c[0]), y: CGFloat(c[1]), width: CGFloat(c[2] - c[0]), height: CGFloat(c[3] - c[1]))
        let w = min(area.width, CGFloat(px))
        let ratio = store.aspectValue ?? (cur.height / max(cur.width, 1))
        let h = min(area.height, w * ratio)
        var r = CGRect(x: cur.midX - w / 2, y: cur.midY - h / 2, width: w, height: h)
        r.origin.x = min(max(area.minX, r.minX), area.maxX - w)
        r.origin.y = min(max(area.minY, r.minY), area.maxY - h)
        crop = r
        store.setCrop(r, m)
        if CGFloat(px) > area.width { store.message = T("照片本身的倍率就比這個高：已經用整個寬度") }
    }

    /// 從線掃圖帶入掃描線：同一張照片（檔名一樣）時位置完全一樣
    private func importScan(from url: URL) {
        guard let data = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(Doc.self, from: data),
              case .array(let v)? = d.options["scan"], v.count >= 4 else { store.message = T("那張線掃圖還沒有掃描線"); return }
        let mine = store.photoPath.map(PhotoBlockName.display) ?? "", theirs = d.options["photo"]?.string.map(PhotoBlockName.display) ?? ""
        let f = Array(v.prefix(4).compactMap(\.number))
        guard f.count == 4 else { return }
        if let i = mk.marks.firstIndex(where: { $0.t == "line" }) { mk.marks[i].p = f; mk.selected = i }
        else { mk.add(PhotoMark(t: "line", p: f, c: "yellow", a: true), store); mk.tool = .select }
        mk.save(store)
        store.message = mine == theirs ? T("已帶入「\(url.pearliteName)」的掃描線")
                                       : T("已帶入掃描線；不過那張線掃圖用的是另一張照片（\(theirs)），位置可能要再拖一下")
    }

    private func applyMeasure() {
        guard let a, let b, let v = Double(lengthText.trimmingCharacters(in: .whitespaces)), v > 0 else { return }
        let px = Double(hypot(b.x - a.x, b.y - a.y))
        guard px > 2 else { return }
        let nmLen = v * (unit == "mm" ? 1e6 : (unit == "μm" ? 1e3 : 1))
        let nm = nmLen / px
        store.setOptions(["nm": .number((nm * 1e4).rounded() / 1e4), "scale_src": .string("measure")])
        store.message = T("每像素 \(String(format: "%.3g", nm)) nm")
    }

    // ── 裁切框：拖框裡移動、拖角改大小 ─────────────────────────────────
    private func cropDrag(k: CGFloat, m: PhotoMeta) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard let cur = crop else { return }
                let p = CGPoint(x: v.location.x / k, y: v.location.y / k)
                if grab == nil {
                    origin = cur
                    let s0 = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
                    let corners = [CGPoint(x: cur.minX, y: cur.minY), CGPoint(x: cur.maxX, y: cur.minY),
                                   CGPoint(x: cur.minX, y: cur.maxY), CGPoint(x: cur.maxX, y: cur.maxY)]
                    let fixed = store.doc?.options["crop_fw"]?.number != nil || store.doc?.options["crop_mag"]?.number != nil
                    if !fixed, let i = corners.firstIndex(where: { hypot($0.x - s0.x, $0.y - s0.y) < 14 / k }) { grab = .corner(i) }
                    else if cur.contains(s0) { grab = .move(s0) }
                    else { return }
                }
                guard let o = origin, let grab else { return }
                let bounds = CGRect(x: 0, y: 0, width: m.w, height: m.h)
                var r = o
                switch grab {
                case .move(let s0):
                    r.origin.x = min(max(0, o.minX + p.x - s0.x), bounds.maxX - o.width)
                    r.origin.y = min(max(0, o.minY + p.y - s0.y), bounds.maxY - o.height)
                case .corner(let i):
                    // 對角固定，拉的這個角跟著手；選了比例就照比例
                    let fixed = CGPoint(x: i % 2 == 0 ? o.maxX : o.minX, y: i < 2 ? o.maxY : o.minY)
                    var w = max(32, abs(p.x - fixed.x)), h = max(32, abs(p.y - fixed.y))
                    if let want = store.aspectValue { if h / w > want { h = w * want } else { w = h / want } }
                    r = CGRect(x: i % 2 == 0 ? fixed.x - w : fixed.x, y: i < 2 ? fixed.y - h : fixed.y, width: w, height: h)
                        .intersection(bounds)
                }
                crop = r
            }
            .onEnded { _ in
                if let crop, let m = meta, crop != origin { store.setCrop(crop, m) }
                grab = nil; origin = nil
            }
    }

    // ── 量比例尺：拖兩端、拖整條、空白處重畫 ───────────────────────────────
    private func lineDrag(k: CGFloat, m: PhotoMeta) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let p = CGPoint(x: v.location.x / k, y: v.location.y / k)
                if lineGrab == nil {
                    let s0 = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
                    if let a, let b {
                        lineOrigin = (a, b)
                        if hypot(a.x - s0.x, a.y - s0.y) < 12 / k { lineGrab = 0 }
                        else if hypot(b.x - s0.x, b.y - s0.y) < 12 / k { lineGrab = 1 }
                        else if PhotoScanEditor.segmentDistance(s0, a, b) < 8 / k { lineGrab = 2 }
                        else { lineGrab = 3; lineOrigin = (s0, s0) }
                    }
                }
                guard let (oa, ob) = lineOrigin, let g = lineGrab else { return }
                let s0 = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
                let flat = { (q: CGPoint, from: CGPoint) -> CGPoint in        // 接近水平、垂直就拉正
                    if abs(q.y - from.y) < 6 / k { return CGPoint(x: q.x, y: from.y) }
                    return q
                }
                var na: CGPoint, nb: CGPoint
                switch g {
                case 0: na = flat(p, ob); nb = ob
                case 1: na = oa; nb = flat(p, oa)
                case 2: na = CGPoint(x: oa.x + p.x - s0.x, y: oa.y + p.y - s0.y); nb = CGPoint(x: ob.x + p.x - s0.x, y: ob.y + p.y - s0.y)
                default: na = s0; nb = flat(p, s0)
                }
                a = na; b = nb
            }
            .onEnded { _ in lineGrab = nil; lineOrigin = nil }
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        if store.microMode == .marks, let m = meta {
            switch press.key {
            case .escape:                                     // 畫完按 Esc＝回到選取；在選取再按＝取消選取；再按＝離開
                if mk.tool != .select {
                    if mk.trace.count >= 2 { mk.finishTrace(store, m) } else { mk.trace = [] }
                    mk.draft = nil
                    mk.tool = .select
                } else if mk.selected != nil { mk.deselect(store) } else { store.photoEditing = false }
                return .handled
            case .return:
                if !mk.trace.isEmpty { mk.finishTrace(store, m) } else if mk.autoEdit != nil { mk.tool = .select }
                return .handled
            case .delete, .deleteForward:
                if mk.trace.count > 0 { mk.trace.removeLast() }
                else if mk.autoEdit != nil { mk.removeLastAnchor(m, store: store) }
                else { mk.remove(store) }
                return .handled
            default:
                let dirs: [KeyEquivalent: (CGFloat, CGFloat)] = [.leftArrow: (-1, 0), .rightArrow: (1, 0), .upArrow: (0, -1), .downArrow: (0, 1)]
                guard let (dx, dy) = dirs[press.key], mk.selected != nil else { return .ignored }
                let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
                mk.nudge(dx * step, dy * step, m, store: store)
                return .handled
            }
        }
        if press.key == .escape { store.photoEditing = false; return .handled }
        guard store.microMode == .crop, var r = crop, let m = meta else { return .ignored }
        let dirs: [KeyEquivalent: (CGFloat, CGFloat)] = [.leftArrow: (-1, 0), .rightArrow: (1, 0), .upArrow: (0, -1), .downArrow: (0, 1)]
        guard let (dx, dy) = dirs[press.key] else { return .ignored }
        let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
        r.origin.x = min(max(0, r.minX + dx * step), CGFloat(m.w) - r.width)
        r.origin.y = min(max(0, r.minY + dy * step), CGFloat(m.h) - r.height)
        crop = r
        store.setCrop(r, m, live: true)
        return .handled
    }
}

// ── 成品圖上點比例尺：長度（一格一格加減）、顏色、位置、字、底框 ──────────────────
struct ScaleBarCard: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let cur = store.doc?.options["sb_nm"]?.number ?? store.autoBarNm() ?? 1000
        let nice = Store.niceLengths
        let i = nice.firstIndex { $0 >= cur * 0.999 } ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(T("比例尺")).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            HStack(spacing: 6) {
                Text(T("長度"))
                Spacer(minLength: 12)
                Button { store.setOption("sb_nm", .number(nice[max(0, i - 1)])) } label: { Image(systemName: "minus") }
                    .disabled(i == 0)
                Text(Store.lengthText(cur)).monospacedDigit().frame(minWidth: 58)
                Button { store.setOption("sb_nm", .number(nice[min(nice.count - 1, i + 1)])) } label: { Image(systemName: "plus") }
                if store.doc?.options["sb_nm"]?.number != nil {
                    Button(T("自動")) { store.setOption("sb_nm", .null) }.help(T("回到自動：約照片寬的 1/5"))
                }
            }
            .controlSize(.small)
            VStack(alignment: .leading, spacing: 6) {
                Text(T("樣式"))
                ScaleBarStylePicker()
            }
            HStack {
                Text(T("顏色"))
                Spacer(minLength: 12)
                Picker("", selection: Binding(get: { store.currentChoice("sb_color") }, set: { store.setOption("sb_color", .string($0)) })) {
                    Text(T("自動")).tag("auto"); Text(T("白")).tag("white"); Text(T("黑")).tag("black")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack {
                Text(T("位置"))
                Spacer(minLength: 12)
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow { corner("upper left"); corner("upper right") }
                    GridRow { corner("lower left"); corner("lower right") }
                }
            }
            HStack {
                Toggle(T("寫長度"), isOn: Binding(get: { store.doc?.options["sb_label"]?.bool ?? true }, set: { store.setOption("sb_label", .bool($0)) }))
                Spacer()
                Toggle(T("底框"), isOn: Binding(get: { store.doc?.options["sb_box"]?.bool ?? false }, set: { store.setOption("sb_box", .bool($0)) }))
                    .help(T("照片太花、比例尺看不清楚時襯一塊半透明的底"))
            }
            .toggleStyle(.switch).controlSize(.small)
        }
        .padding(16)
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    static let styles: [(String, String)] = [("classic", T("經典：字在線上方")), ("side", T("字在旁邊")), ("box", T("底框：半透明圓角底")),
                                             ("ticks", T("端點刻度")), ("outline", T("描邊：白線白字加細黑邊，照片很花也看得清楚"))]

    private func corner(_ pos: String) -> some View {
        let on = store.currentChoice("sb_pos") == pos
        return Button { store.setOption("sb_pos", .string(pos)) } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(on ? Theme.accent : Color.secondary.opacity(0.25))
                .frame(width: 22, height: 14)
        }
        .buttonStyle(.plain)
        .help(["upper left": T("左上"), "upper right": T("右上"), "lower left": T("左下"), "lower right": T("右下")][pos] ?? pos)
    }
}

/// 成品圖上點照片：裁切、量比例尺
struct MicroCard: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(T("照片")).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            if let s = store.pixelScale {
                Label(T("每像素 \(String(format: "%.3g", s.nm)) nm（\(s.source)）"), systemImage: "ruler")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Text(T("比例"))
                Spacer(minLength: 12)
                Picker("", selection: Binding(get: { store.currentChoice("aspect_ratio") }, set: { v in
                    store.setOptions(["aspect_ratio": .string(v), "crop": .null])
                })) {
                    ForEach(Store.aspectChoices, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden().fixedSize()
            }
            HStack {
                Button { done(); store.microMode = .crop; store.photoEditing = true } label: { Label(T("裁切…"), systemImage: "crop") }
                Button { done(); store.microMode = .measure; store.photoEditing = true } label: { Label(T("量比例尺…"), systemImage: "ruler") }
                Button { done(); store.microMode = .marks; store.photoEditing = true } label: { Label(T("標註…"), systemImage: "scribble.variable") }
            }
            .buttonStyle(.glass)
        }
        .padding(16)
        .frame(width: L10n.lang == "en" ? 350 : 300)            // 英文按鈕比較長
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

/// 比例尺樣式的小預覽（深灰底上一條白色比例尺）
/// 比例尺樣式：每一種畫成一個小縮圖，點一下選它（選中的有強調色的框）。畫布上的比例尺小卡、右邊設定都用這個
struct ScaleBarStylePicker: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ScaleBarCard.styles, id: \.0) { id, name in
                let on = store.currentChoice("sb_style") == id
                Button { store.setOption("sb_style", .string(id)) } label: {
                    ScaleBarStylePreview(style: id)          // 五個平分整排的寬：左右和上下的設定對齊
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(on ? Theme.accent : Color.primary.opacity(0.08), lineWidth: on ? Theme.selectLine : 0.5))
                        .contentShape(RoundedRectangle(cornerRadius: Theme.radiusSmall))
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct ScaleBarStylePreview: View {
    let style: String

    var body: some View {
        Canvas { ctx, sz in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: Theme.radiusSmall), with: .color(Color(white: 0.32)))
            let w = sz.width * 0.5, th: CGFloat = style == "outline" ? 3 : 2.5
            var x = (sz.width - w) / 2, y = sz.height * 0.66
            if style == "side" { x = sz.width - w - 5; y = sz.height / 2 }
            if style == "box" {
                ctx.fill(Path(roundedRect: CGRect(x: x - 4, y: sz.height * 0.22, width: w + 8, height: sz.height * 0.62), cornerRadius: 3),
                         with: .color(.black.opacity(0.6)))
            }
            let bar = CGRect(x: x, y: y, width: w, height: th)
            if style == "outline" { ctx.fill(Path(bar.insetBy(dx: -0.8, dy: -0.8)), with: .color(.black)) }
            ctx.fill(Path(bar), with: .color(.white))
            if style == "ticks" {
                for tx in [x, x + w - 1] { ctx.fill(Path(CGRect(x: tx, y: y - 3, width: 1, height: th + 6)), with: .color(.white)) }
            }
            // 字：用短的白色小方塊代表
            let tw: CGFloat = 10, tht: CGFloat = 3
            let tr = style == "side" ? CGRect(x: x - tw - 3, y: y + th / 2 - tht / 2, width: tw, height: tht)
                                     : CGRect(x: x + w / 2 - tw / 2, y: y - tht - 3, width: tw, height: tht)
            if style == "outline" { ctx.fill(Path(tr.insetBy(dx: -0.8, dy: -0.8)), with: .color(.black)) }
            ctx.fill(Path(roundedRect: tr, cornerRadius: 1), with: .color(.white.opacity(style == "outline" ? 1 : 0.85)))
        }
    }
}

/// 照片檔名：存的是「images/1A2B3C4D-原檔名」，只看原檔名
enum PhotoBlockName {
    static func display(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        if path.hasPrefix("images/"), name.count > 9, name[name.index(name.startIndex, offsetBy: 8)] == "-" { return String(name.dropFirst(9)) }
        return name
    }
}

extension Store {
    /// 換儀器：這張照片用它，下一張照片也先用它
    func setRef(_ v: JSONValue) {
        setOption("ref_mm", v)
        if let d = v.number { UserDefaults.standard.set(d, forKey: "lastRefMM") }
    }

    /// 照片上有幾個標註（面板按鈕上顯示）
    var markCount: Int {
        var n = 0
        if case .array(let a)? = doc?.options["marks"] { n = a.count }
        if n == 0, doc?.options["scanline"].map({ $0 != .null }) == true { n = 1 }
        return n
    }

    /// 圖庫裡的線掃圖（帶掃描線用）
    func linescanDocs() -> [URL] { myDocs.filter { docTemplates[$0] == "linescan" } }
}
