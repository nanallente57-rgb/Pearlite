// Pearlite 2：照片＋掃描線（線掃的照片條、疊在照片上）。
// 掃描線＝照片上的兩個點：起點＝線掃的第一個距離、終點＝最後一個；在畫布上直接拖兩端（位置、長度、角度一次搞定），
// 照片的比例尺也從這裡來（掃描線多長＝線掃多長）。分格：沿掃描線截一條照片條（高＝strip_h）；
// 疊加：曲線畫在掃描線的一側（高＝curve_h，有正負）。在成品圖上點照片條／照片：換掃描線顏色、方向鍵微調。
import AppKit
import ImageIO
import SwiftUI

/// 掃描線（照片像素座標，左上角為原點）
struct ScanGeom: Equatable {
    var p0: CGPoint
    var p1: CGPoint
    var strip: Double        // 照片條的高（照片高的比例）
    var curve: Double?       // 曲線區的高（照片高的比例；正＝掃描方向的左手邊，往右掃時＝上面；nil＝自動）

    var length: CGFloat { hypot(p1.x - p0.x, p1.y - p0.y) }
    var u: CGVector { let l = max(length, 1e-6); return CGVector(dx: (p1.x - p0.x) / l, dy: (p1.y - p0.y) / l) }
    var n: CGVector { CGVector(dx: u.dy, dy: -u.dx) }
    var mid: CGPoint { CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2) }

    /// 疊加時曲線畫在哪邊、多高（和引擎的 auto_curve_h 一樣：哪邊空間大就畫哪邊）
    func curveH(_ size: CGSize) -> Double {
        if let c = curve { return c }
        let up = Self.room(mid, n, size), dn = Self.room(mid, CGVector(dx: -n.dx, dy: -n.dy), size)
        let h = min(0.45 * size.height, 0.7 * max(up, dn)) / size.height
        return up >= dn ? h : -h
    }

    static func room(_ p: CGPoint, _ d: CGVector, _ s: CGSize) -> CGFloat {
        var ts: [CGFloat] = []
        if d.dx > 1e-9 { ts.append((s.width - p.x) / d.dx) } else if d.dx < -1e-9 { ts.append(-p.x / d.dx) }
        if d.dy > 1e-9 { ts.append((s.height - p.y) / d.dy) } else if d.dy < -1e-9 { ts.append(-p.y / d.dy) }
        return max(0, ts.min() ?? 0)
    }

    /// 差不到半個像素就當同一個位置（存檔時會四捨五入）
    func near(_ o: ScanGeom?, tol: CGFloat = 0.5) -> Bool {
        guard let o else { return false }
        return hypot(p0.x - o.p0.x, p0.y - o.p0.y) < tol && hypot(p1.x - o.p1.x, p1.y - o.p1.y) < tol
    }

    mutating func move(_ d: CGVector) { p0.x += d.dx; p0.y += d.dy; p1.x += d.dx; p1.y += d.dy }

    mutating func rotate(degrees: Double) {
        let c = mid, a = degrees * .pi / 180
        func r(_ p: CGPoint) -> CGPoint {
            let x = p.x - c.x, y = p.y - c.y
            return CGPoint(x: c.x + x * cos(a) - y * sin(a), y: c.y + x * sin(a) + y * cos(a))
        }
        p0 = r(p0); p1 = r(p1)
    }

    /// 範圍框的四個角：分格＝掃描線上下各半條照片條；疊加＝掃描線到曲線區的另一邊
    func band(stack: Bool, size: CGSize) -> [CGPoint] {
        let h = stack ? strip * size.height / 2 : curveH(size) * size.height
        let a = stack ? -h : 0
        return [p0 + n * a, p1 + n * a, p1 + n * h, p0 + n * h]
    }

    /// 改高度的小把手（分格上下各一個、疊加在曲線區那一邊）
    func bandHandles(stack: Bool, size: CGSize) -> [CGPoint] {
        if stack { let h = strip * size.height / 2; return [mid + n * h, mid + n * -h] }
        return [mid + n * (curveH(size) * size.height)]
    }
}

func + (p: CGPoint, v: CGVector) -> CGPoint { CGPoint(x: p.x + v.dx, y: p.y + v.dy) }
func * (v: CGVector, k: Double) -> CGVector { CGVector(dx: v.dx * k, dy: v.dy * k) }

@MainActor enum PhotoCache {
    static var images: [String: NSImage] = [:]
    static var sizes: [String: CGSize] = [:]
    static var gray: [String: GrayImage] = [:]
    static var meta: [String: PhotoMeta] = [:]
}

/// 照片的灰階像素（找分層邊緣用）＋粗糙度（紋理：反應層粗、基材平滑，亮暗不一定不同）
struct GrayImage {
    let w: Int, h: Int, px: [UInt8]
    let rough: [Float]

    init(w: Int, h: Int, px: [UInt8]) {
        self.w = w; self.h = h; self.px = px
        let g = px.map { Float($0) }
        let b = GrayImage.boxBlur(g, w: w, h: h, r: 2)
        var d = [Float](repeating: 0, count: g.count)
        for i in g.indices { d[i] = abs(g[i] - b[i]) }
        rough = GrayImage.boxBlur(d, w: w, h: h, r: 4)
    }

    /// 方框模糊（積分圖）
    static func boxBlur(_ a: [Float], w: Int, h: Int, r: Int) -> [Float] {
        let W1 = w + 1
        var S = [Double](repeating: 0, count: W1 * (h + 1))
        for y in 0..<h {
            var row = 0.0
            for x in 0..<w { row += Double(a[y * w + x]); S[(y + 1) * W1 + x + 1] = S[y * W1 + x + 1] + row }
        }
        var out = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let y0 = max(0, y - r), y1 = min(h, y + r + 1)
            for x in 0..<w {
                let x0 = max(0, x - r), x1 = min(w, x + r + 1)
                let s = S[y1 * W1 + x1] - S[y0 * W1 + x1] - S[y1 * W1 + x0] + S[y0 * W1 + x0]
                out[y * w + x] = Float(s / Double((y1 - y0) * (x1 - x0)))
            }
        }
        return out
    }

    func at(_ x: Double, _ y: Double) -> Double? {
        let xi = Int(x.rounded()), yi = Int(y.rounded())
        guard xi >= 0, yi >= 0, xi < w, yi < h else { return nil }
        return Double(px[yi * w + xi])
    }

    func roughAt(_ x: Double, _ y: Double) -> Double {
        let xi = min(max(0, Int(x.rounded())), w - 1), yi = min(max(0, Int(y.rounded())), h - 1)
        return Double(rough[yi * w + xi])
    }

    /// 沿著掃描線（t＝離起點幾個像素）的邊緣強度：橫跨線的方向取平均、平滑後取變化量，最強的幾處≈1。
    /// 亮暗和粗糙度各算一次取大的（粗糙的反應層和平滑的基材常常亮暗差不多，靠紋理才分得出來）
    func edges(_ g: ScanGeom, from t0: Double, count: Int, halfWidth hw: Double, sx: Double, sy: Double) -> [Double] {
        let u = g.u, n = g.n, step = max(1, hw / 4)
        var I = [Double](repeating: .nan, count: count), R = I
        for i in 0..<count {
            let t = t0 + Double(i)
            var sum = 0.0, sr = 0.0, c = 0.0, k = -hw
            while k <= hw {
                let x = (g.p0.x + u.dx * t + n.dx * k) * sx, y = (g.p0.y + u.dy * t + n.dy * k) * sy
                if let v = at(x, y) { sum += v; sr += roughAt(x, y); c += 1 }
                k += step
            }
            if c > 0 { I[i] = sum / c; R[i] = sr / c }
        }
        func grad(_ P: [Double], _ d: Int) -> [Double] {
            var S = P
            for i in 0..<count {
                let win = P[max(0, i - 2)...min(count - 1, i + 2)].filter { !$0.isNaN }
                S[i] = win.isEmpty ? .nan : win.reduce(0, +) / Double(win.count)
            }
            var G = [Double](repeating: 0, count: count)
            if count > 2 * d { for i in d..<(count - d) where !S[i - d].isNaN && !S[i + d].isNaN { G[i] = abs(S[i + d] - S[i - d]) } }
            let top = G.sorted()[Int(Double(count - 1) * 0.98)]
            return top > 0 ? G.map { min(1, $0 / top) } : G
        }
        guard count > 8 else { return [Double](repeating: 0, count: count) }
        let GI = grad(I, 2), GR = grad(R, 4)
        return zip(GI, GR).map { max($0, $1) }
    }
}

extension Store {
    var photoPath: String? {
        guard let key = spec?.photo?.key, let p = doc?.options[key]?.string, !p.isEmpty else { return nil }
        return p
    }
    var isStackLayout: Bool { currentChoice("layout") == "stack" }
    var scanColor: Color { currentChoice("scan_color") == "white" ? .white : Color(hex: "#FFD400") }

    static func photoURL(_ rel: String) -> URL {
        DataDir.resolve(rel)
    }

    func photoImage() -> NSImage? {
        guard let p = photoPath else { return nil }
        if let i = PhotoCache.images[p] { return i }
        let i = NSImage(contentsOf: Store.photoURL(p))
        PhotoCache.images[p] = i
        return i
    }

    /// 照片的像素大小（和引擎用的一樣）
    func photoSize() -> CGSize? {
        guard let p = photoPath else { return nil }
        if let s = PhotoCache.sizes[p] { return s }
        guard let src = CGImageSourceCreateWithURL(Store.photoURL(p) as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let s = CGSize(width: w, height: h)
        PhotoCache.sizes[p] = s
        return s
    }

    func photoGray() -> GrayImage? {
        guard let p = photoPath else { return nil }
        if let gimg = PhotoCache.gray[p] { return gimg }
        guard let cg = photoImage()?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let gimg = GrayImage(w: w, h: h, px: buf)
        PhotoCache.gray[p] = gimg
        return gimg
    }

    /// 吸附用：數據裡各區的交界、掃描範圍（有區域表就用它，沒有就照數據自動判斷）
    func scanBounds() async -> (bounds: [Double], range: (Double, Double), autoRows: [[String]]?)? {
        guard let d = doc, let plain = try? Engine.plain(d),
              let reply = try? await engine.request(["cmd": "scan_bounds", "doc": plain]),
              let r = reply["range"] as? [Double], r.count == 2 else { return nil }
        return (reply["bounds"] as? [Double] ?? [], (r[0], r[1]), reply["rows"] as? [[String]])
    }

    /// 照片條鎖定比例：框的高÷長＝照片條在圖上的高÷寬（不會被壓扁）
    var stripLocked: Bool { (doc?.options["strip_lock"]?.bool ?? true) && spec?.photo?.stripRatio != nil }

    /// 套用鎖定比例：改了長度就跟著改高度；拖高度把手（fromHeight）就反過來改長度（以中點為準）
    func locked(_ g: ScanGeom, fromHeight: Bool = false) -> ScanGeom {
        guard let size = photoSize(), let r = spec?.photo?.stripRatio, r > 0 else { return g }
        var n = g
        if fromHeight {
            let L = n.strip * size.height / r, m = n.mid, u = n.u
            n.p0 = m + u * (-L / 2); n.p1 = m + u * (L / 2)
        } else {
            n.strip = r * Double(n.length) / size.height
        }
        return n
    }

    func setStripLock(_ on: Bool) {
        if on, var g = scanGeom() {
            g = locked(g)
            setScan(g)
        }
        setOption("strip_lock", .bool(on))
    }

    func scanGeom() -> ScanGeom? {
        guard let size = photoSize() else { return nil }
        var s: [Double] = [0.1, 0.5, 0.9, 0.5]          // 沒設過：照片中間一條橫線（和引擎一樣）
        if case .array(let a)? = doc?.options["scan"] {
            let v = a.prefix(4).compactMap(\.number)
            if v.count == 4 { s = v }
        }
        return ScanGeom(p0: CGPoint(x: s[0] * size.width, y: s[1] * size.height),
                        p1: CGPoint(x: s[2] * size.width, y: s[3] * size.height),
                        strip: doc?.options["strip_h"]?.number ?? 0.12,
                        curve: doc?.options["curve_h"]?.number)
    }

    func setScan(_ g: ScanGeom, live: Bool = false, exact: Bool? = nil) {
        guard let size = photoSize() else { return }
        let r = { (v: CGFloat) in JSONValue.number((Double(v) * 1e5).rounded() / 1e5) }
        var kv: [String: JSONValue] = ["scan": .array([r(g.p0.x / size.width), r(g.p0.y / size.height), r(g.p1.x / size.width), r(g.p1.y / size.height)]),
                                       "strip_h": .number((g.strip * 1e4).rounded() / 1e4),
                                       "curve_h": g.curve.map { .number(($0 * 1e4).rounded() / 1e4) } ?? .null]
        if exact == false, doc?.options["scan_exact"] != nil { kv["scan_exact"] = .null }
        (live ? setOptionsLive : setOptions)(kv)
    }

    /// 方向鍵微調。照片條：移的是照片（X 軸不動，掃描線往反方向走）；疊在照片上：移的是線掃
    func nudgeScan(dx: CGFloat, dy: CGFloat, big: Bool) {
        guard let size = photoSize(), var g = scanGeom() else { return }
        if g.curve == nil { g.curve = g.curveH(size) }     // 曲線畫在哪一邊先定下來：移過照片中間也不會突然翻到另一邊
        let step = max(1, size.width / 800) * (big ? 10 : 1)
        if isStackLayout {
            let u = g.u, n = g.n
            g.move(CGVector(dx: (-dx * u.dx + dy * n.dx) * step, dy: (-dx * u.dy + dy * n.dy) * step))
        } else {
            g.move(CGVector(dx: dx * step, dy: dy * step))
        }
        if isStackLayout { liveStrip = true }          // 照片條：畫布先自己畫，不等新圖
        setScan(g, live: true)
    }

    /// 加照片（或換一張）：複製進 Pearlite、掃描線重設，先試著找照片上畫好的掃描線，然後打開畫布上的調整
    func addPhoto(_ url: URL) {
        guard let key = spec?.photo?.key, let rel = importPhoto(url) else { return }
        setOptions([key: .string(rel), "scan": .null, "curve_h": .null])
        if stripLocked, let g = scanGeom() { setScan(locked(g)) }
        photoEditing = true
        Task { await guessScan(announce: false) }
    }

    func removePhoto() {
        guard let key = spec?.photo?.key else { return }
        photoEditing = false
        setOption(key, .null)
    }

    /// 照片上已經畫了彩色掃描線（EDS 軟體匯出的照片常有）就直接用它
    func guessScan(announce: Bool) async {
        guard let rel = photoPath else { return }
        var ask: [String: Any] = ["cmd": "scan_guess", "path": rel]
        if let d = doc, let plain = try? Engine.plain(d) { ask["doc"] = plain }
        let reply = try? await engine.request(ask)
        if let a = reply?["scan"] as? [Double], a.count == 4 {
            setOptions(["scan": .array(a.map { .number($0) }), "curve_h": .null, "scan_exact": .bool(true)])
            if stripLocked, let g = scanGeom() { setScan(locked(g)) }
            message = T("找到照片上畫好的掃描線")
        } else if !announce, let a = reply?["fit"] as? [Double], a.count == 4 {      // 照片有比例、數據有距離：先把長度設對
            setOptions(["scan": .array(a.map { .number($0) }), "curve_h": .null])
            if stripLocked, let g = scanGeom() { setScan(locked(g)) }
            message = T("掃描線長度已照照片的比例設好，拖到掃描的位置")
        } else if announce {
            message = T("照片上沒有找到畫好的彩色掃描線，直接拖兩端來調整")
        }
    }

    static func pickPhoto(_ done: (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .bmp, .image]
        panel.allowsMultipleSelection = false
        panel.message = T("選擇 SEM 照片（PNG、JPG、TIFF）")
        if panel.runModal() == .OK, let u = panel.url { done(u) }
    }
}

// ── 畫掃描線、範圍框（設定面板的縮圖、畫布上的調整共用）────────────────────
struct ScanOverlay: View {
    let geom: ScanGeom
    let size: CGSize            // 照片像素
    let stack: Bool
    let color: Color
    var handles = false
    var ticks: [Double] = []    // 數據的分區交界在掃描線上的位置（0＝起、1＝訖）
    var aligned = false         // 剛吸附到照片的分層：刻度變藍
    var activeTick: Int? = nil  // 正在拖的刻度
    var tickLabel: String? = nil

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / size.width
            let v = { (p: CGPoint) in CGPoint(x: p.x * k, y: p.y * k) }
            let band = geom.band(stack: stack, size: size).map(v)
            var poly = Path(); poly.addLines(band); poly.closeSubpath()
            if stack {                                      // 照片條：框外調暗，像裁切
                var dim = Path(CGRect(origin: .zero, size: sz)); dim.addPath(poly)
                ctx.fill(dim, with: .color(.black.opacity(0.42)), style: FillStyle(eoFill: true))
                ctx.stroke(poly, with: .color(.white.opacity(0.85)), lineWidth: 1)
            } else {                                        // 疊加：曲線會畫在這塊
                ctx.fill(poly, with: .color(.white.opacity(0.10)))
                ctx.stroke(poly, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            var line = Path(); line.move(to: v(geom.p0)); line.addLine(to: v(geom.p1))
            ctx.stroke(line, with: .color(.black.opacity(0.35)), lineWidth: handles ? 4 : 3)
            ctx.stroke(line, with: .color(color), lineWidth: handles ? 2 : 1.5)
            let half = stack ? geom.strip * size.height / 2 : 0.05 * size.height
            for (i, f) in ticks.enumerated() where f > 0 && f < 1 {
                let c = geom.p0 + geom.u * (Double(geom.length) * f)
                let on = i == activeTick
                var t = Path(); t.move(to: v(c + geom.n * half)); t.addLine(to: v(c + geom.n * -half))
                ctx.stroke(t, with: .color(.black.opacity(0.35)), lineWidth: on ? 4.5 : 3)
                ctx.stroke(t, with: .color(aligned || on ? .accentColor : .white),
                           style: StrokeStyle(lineWidth: on ? 2.5 : (aligned ? 2 : 1.2), dash: aligned || on ? [] : [3, 2]))
                if on, let tickLabel {
                    let txt = ctx.resolve(Text(tickLabel).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white))
                    let ts = txt.measure(in: CGSize(width: 200, height: 40))
                    let top = v(c + geom.n * half)
                    let r = CGRect(x: top.x - ts.width / 2 - 6, y: top.y - ts.height - 10, width: ts.width + 12, height: ts.height + 4)
                    ctx.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(.accentColor))
                    ctx.draw(txt, at: CGPoint(x: r.midX, y: r.midY))
                }
            }
            guard handles else { return }
            for (p, label, off) in [(geom.p0, T("起"), -1.0), (geom.p1, T("訖"), 1.0)] {
                let c = v(p)
                let r = CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
                ctx.fill(Path(ellipseIn: r), with: .color(.white))
                ctx.stroke(Path(ellipseIn: r), with: .color(.accentColor), lineWidth: 2)
                let txt = ctx.resolve(Text(label).font(.caption.weight(.bold)).foregroundStyle(.white))
                let ts = txt.measure(in: CGSize(width: 200, height: 40))
                let d = 10 + (abs(geom.u.dx) * ts.width + abs(geom.u.dy) * ts.height) / 2      // 字寬不同（From、起）都離端點一樣遠
                ctx.draw(txt, at: CGPoint(x: c.x + geom.u.dx * d * off, y: c.y + geom.u.dy * d * off))
            }
            let ang = Angle(radians: atan2(geom.u.dy, geom.u.dx))
            for h in geom.bandHandles(stack: stack, size: size) {
                let c = v(h)
                var g = ctx
                g.translateBy(x: c.x, y: c.y); g.rotate(by: ang)
                let r = CGRect(x: -12, y: -4, width: 24, height: 8)
                g.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(.white))
                g.stroke(Path(roundedRect: r, cornerRadius: 4), with: .color(.accentColor), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
    }
}

// ── 設定面板「數據」裡的照片：縮圖上看得到掃描線，點一下在畫布上調整 ────────────
struct PhotoBlock: View {
    let spec: PhotoSpec
    @EnvironmentObject var store: Store

    var body: some View {
        let stack = store.isStackLayout
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(spec.title).font(.subheadline.weight(.medium))
                Spacer()
                Button(T("換一張…")) { Store.pickPhoto { store.addPhoto($0) } }
                Button { withAnimation(.snappy(duration: 0.3)) { store.removePhoto() } } label: {
                    Image(systemName: "xmark.circle.fill").font(.body)
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("移除照片"))
            }
            .controlSize(.small)
            if let img = store.photoImage(), let size = store.photoSize(), let g = store.scanGeom() {
                let th = min(140, 290 * size.height / max(size.width, 1))       // 固定大小：面板重新排版時不會被擠窄又撐開
                Button { store.photoEditing = true } label: {
                    Image(nsImage: img).resizable().interpolation(.medium)
                        .frame(width: th * size.width / max(size.height, 1), height: th)
                        .overlay { ScanOverlay(geom: g, size: size, stack: stack, color: store.scanColor) }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(stack ? T("在畫布上調整照片條的範圍") : T("在畫布上調整掃描線"))
                Text(stack ? T("點照片調整照片條截哪一段；在圖上點照片條可以用方向鍵微調。")
                           : T("點照片調整掃描線；曲線沿著掃描線畫，比例尺照掃描線的長度算。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.photoPath != nil {             // 移除照片的動畫中不要閃這句
                Text(T("找不到這張照片的檔案")).font(.callout).foregroundStyle(.secondary)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// ── 畫布上的調整：照片放大，直接拖掃描線 ─────────────────────────────────
struct PhotoScanEditor: View {
    @EnvironmentObject var store: Store
    @State private var g: ScanGeom?
    @State private var grab: Grab?
    @State private var origin: ScanGeom?
    @FocusState private var focused: Bool
    @State private var bounds: [Double] = []            // 數據的分區交界
    @State private var range: (Double, Double)?          // 掃描範圍（起、訖）
    @State private var autoRows: [[String]]?             // 區域表還是空的：自動判斷的結果（拖刻度時先填進去）
    // 吸附：靠近就吸（12 pt 內）、吸住後拉開 22 pt 才放；放掉後 0.6 秒內不再吸；
    // 從吸好的位置開始拖（要微調）：離開那附近之前不吸；按住 ⌘ 不吸；方向鍵永遠不吸
    @State private var snapped = false
    @State private var quietUntil = Date.distantPast
    @State private var quietNear: ScanGeom?
    @State private var lastSnap: ScanGeom?               // 上一次拖完停在吸附的位置
    @State private var tickDrag: (index: Int, f: Double)?   // 正在拖的區域交界刻度、拖到哪（0–1）
    @State private var tickCursor = false

    private enum Grab { case p0, p1, band, tick(Int), move(CGPoint), draw(CGPoint) }

    private var isAligned: Bool { snapped || (g?.near(lastSnap) ?? false) }

    private var baseTicks: [Double] {
        guard let r = range, r.1 > r.0 else { return [] }
        return bounds.map { ($0 - r.0) / (r.1 - r.0) }
    }
    private var ticks: [Double] {
        var t = baseTicks
        if let d = tickDrag, d.index < t.count { t[d.index] = d.f }
        return t
    }
    private var tickLabel: String? {
        guard let d = tickDrag, let r = range else { return nil }
        return Store.roundForAxis(r.0 + d.f * (r.1 - r.0), span: r.1 - r.0)
    }

    var body: some View {
        let stack = store.isStackLayout
        VStack(spacing: 12) {
            if let img = store.photoImage(), let size = store.photoSize() {
                GeometryReader { geo in
                    let s = min(geo.size.width / size.width, geo.size.height / size.height)
                    let fit = CGSize(width: size.width * s, height: size.height * s)
                    Image(nsImage: img).resizable().interpolation(.high)
                        .frame(width: fit.width, height: fit.height)
                        .overlay {
                            if let g {
                                ScanOverlay(geom: g, size: size, stack: stack, color: store.scanColor, handles: true,
                                            ticks: ticks, aligned: isAligned, activeTick: tickDrag?.index, tickLabel: tickLabel)
                            }
                        }
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            var on = tickDrag != nil
                            if case .active(let pt) = phase, let g {
                                if case .tick = pick(CGPoint(x: pt.x / s, y: pt.y / s), g, tol: 12 / s, stack: stack, size: size) { on = true }
                            }
                            setTickCursor(on)
                        }
                        .onDisappear { setTickCursor(false) }
                        .gesture(drag(k: s, size: size, stack: stack))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            } else {
                Text(T("找不到照片")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            toolbar(stack)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .escape]) { press in
            key(press)
        }
        .onAppear { g = store.scanGeom(); focused = true }
        .task(id: store.doc?.tables) {
            if let b = await store.scanBounds() { bounds = b.bounds; range = b.range; autoRows = b.autoRows }
        }
        .onChange(of: store.scanGeom()) { _, new in if grab == nil { g = new } }
        #if UITEST
        .onAppear { UITest.snap = { c, r in aligned(c, .move(.zero), radius: r, size: store.photoSize() ?? .zero, stack: stack) }; UITest.showSnapped = { snapped = $0 } }
        #endif
    }

    private func toolbar(_ stack: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(stack ? T("照片條範圍") : T("掃描線")).font(.headline).fixedSize()
                if isAligned {
                    Label(T("已對齊分層"), systemImage: "checkmark").font(.caption).foregroundStyle(Theme.accent)
                        .fixedSize().transition(.opacity)
                        .help(T("數據的分區交界正好落在照片上的分層邊緣"))
                }
                Spacer(minLength: 8)
                if stack && store.spec?.photo?.stripRatio != nil {
                    Toggle(isOn: Binding(get: { store.stripLocked }, set: { store.setStripLock($0) })) {
                        Label(T("鎖定比例"), systemImage: store.stripLocked ? "lock" : "lock.open").fixedSize()
                    }
                    .toggleStyle(.button)
                    .help(T("鎖定時照片條不變形"))
                }
                ScanColorPicker()
                Button(T("自動找線")) { Task { await store.guessScan(announce: true) } }
                    .buttonStyle(.glass)
                    .help(T("照片上已經畫了彩色掃描線（EDS 軟體匯出的照片常有）就直接用它"))
                Button(T("完成")) { store.photoEditing = false }
                    .buttonStyle(.glassProminent)
            }
            // 不能用 fixedSize：視窗算最小高度時會用很窄的寬度量字，整個視窗被撐高
            Text(T("拖動端點或中間調整掃描線，虛線刻度可以調整區域交界；方向鍵微調"))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    // ── 拖曳：點到哪裡決定拖的是什麼 ──────────────────────────────────
    private func drag(k: CGFloat, size: CGSize, stack: Bool) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard let cur = g else { return }
                let p = CGPoint(x: v.location.x / k, y: v.location.y / k)
                if grab == nil {
                    var c0 = cur
                    if !stack, c0.curve == nil { c0.curve = c0.curveH(size) }   // 拖的時候曲線那一邊不會突然翻過去
                    origin = c0
                    grab = pick(CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k), cur, tol: 12 / k, stack: stack, size: size)
                    quietNear = cur.near(lastSnap) ? cur : nil      // 剛吸好又來拖＝要微調：離開附近之前不吸
                    snapped = false
                }
                guard let o = origin, let grab else { return }
                if case .tick(let i) = grab {                        // 拖區域交界：沿掃描線，不能越過隔壁的交界
                    let L = Double(o.length), fs = baseTicks
                    guard L > 0, i < fs.count else { return }
                    let f = ((p.x - o.p0.x) * o.u.dx + (p.y - o.p0.y) * o.u.dy) / L
                    let lo = (i > 0 ? fs[i - 1] : 0) + 0.004, hi = (i < fs.count - 1 ? fs[i + 1] : 1) - 0.004
                    tickDrag = (i, min(max(f, lo), hi))
                    return
                }
                var n = o
                switch grab {
                case .tick: break
                case .p0: n.p0 = angleSnap(p, from: o.p1)
                case .p1: n.p1 = angleSnap(p, from: o.p0)
                case .move(let s): n.move(CGVector(dx: p.x - s.x, dy: p.y - s.y))
                case .band:
                    let d = (p.x - o.mid.x) * o.n.dx + (p.y - o.mid.y) * o.n.dy
                    if stack {
                        n.strip = max(0.02, min(1, 2 * abs(d) / size.height))
                    } else {
                        let c = d / size.height
                        n.curve = abs(c) < 0.03 ? (c < 0 ? -0.03 : 0.03) : max(-1, min(1, c))
                    }
                case .draw(let s):
                    guard hypot(p.x - s.x, p.y - s.y) > 8 / k else { return }
                    n.p0 = s; n.p1 = angleSnap(p, from: s)
                }
                let lock = stack && store.stripLocked
                if lock { n = store.locked(n, fromHeight: { if case .band = grab { return true }; return false }()) }
                // 吸附：區域交界靠近照片上明顯的分層邊緣時輕輕吸住；吸住後要拉開多一點才放，放掉後停一下才再吸
                let rIn = 12 / k, rOut = 22 / k
                if let q = quietNear, !n.near(q, tol: rOut) { quietNear = nil }
                if !NSEvent.modifierFlags.contains(.command), Date() >= quietUntil, quietNear == nil,
                   let s = aligned(n, grab, radius: snapped ? rOut : rIn, size: size, stack: stack) {
                    if !snapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                    snapped = true
                    n = lock ? store.locked(s) : s
                } else if snapped {
                    snapped = false
                    quietUntil = Date().addingTimeInterval(0.6)
                }
                g = n
            }
            .onEnded { _ in
                defer { grab = nil; origin = nil; snapped = false }
                if case .tick(let i) = grab {
                    if let d = tickDrag, let r = range, i < bounds.count {
                        let old = bounds[i], new = r.0 + d.f * (r.1 - r.0)
                        bounds[i] = new                                  // 先在畫面上留在新位置
                        store.moveBoundary(old, to: new, span: r.1 - r.0, autoRows: autoRows)
                        autoRows = nil
                    }
                    tickDrag = nil
                    return
                }
                if let g, g != origin {
                    if case .band = grab { store.setScan(g) } else { store.setScan(g, exact: false) }   // 自己移過＝不再是儀器給的位置
                }
                if case .band = grab {} else { lastSnap = snapped ? g : nil }   // 只改高度：線沒動，對齊的狀態留著
            }
    }

    /// 在拖到的位置附近（沿掃描線方向 ±radius）找一個讓「數據的分區交界」正好落在照片分層邊緣上的位置；
    /// 對得夠好才回傳（吸附），不然 nil。只有移動、拖兩端、重畫會吸；改高度不吸
    private func aligned(_ c: ScanGeom, _ grab: Grab, radius: CGFloat, size: CGSize, stack: Bool) -> ScanGeom? {
        switch grab { case .band, .tick: return nil; default: break }
        if store.doc?.options["scan_exact"]?.bool == true { return nil }   // EDAX 匯入、照片上畫好的線：位置是準的，不吸
        let fr = baseTicks.filter { $0 > 0.01 && $0 < 0.99 }
        let L = Double(c.length), R = Double(radius)
        guard !fr.isEmpty, L > 20, let gray = store.photoGray() else { return nil }
        let tol = max(2, Int(size.width / 320))           // 每個交界可以和邊緣差幾個像素（分層邊緣有寬度、會彎）
        let hw = stack ? min(25, max(4, c.strip * size.height / 2)) : 10
        let Rg = max(R, 0.25 * L)                          // 比較用：整段（±1/4 線長）最好的對齊有多好
        let t0 = -Rg - Double(tol) - 4, count = Int(L + 2 * Rg + 2 * Double(tol) + 8)
        let G = gray.edges(c, from: t0, count: count, halfWidth: hw,
                           sx: Double(gray.w) / size.width, sy: Double(gray.h) / size.height)
        var D = G                                          // 放寬：每一點取附近 ±tol 最強的邊緣
        for i in G.indices { D[i] = G[max(0, i - tol)...min(G.count - 1, i + tol)].max() ?? 0 }
        let meanD = D.reduce(0, +) / Double(max(1, D.count))
        func score(_ A: [Double], _ d: Double, moveOnly: Bool = false) -> Double {
            let pos: [Double]
            switch moveOnly ? .move(.zero) : grab {
            case .p0: pos = fr.map { d + $0 * (L - d) }
            case .p1, .draw: pos = fr.map { $0 * (L + d) }
            default: pos = fr.map { $0 * L + d }
            }
            // 最對不上的三分之一不算（有的交界在照片上看不出邊緣），其他的平均
            let v = pos.map { t -> Double in let i = Int((t - t0).rounded()); return i >= 0 && i < A.count ? A[i] : 0 }
                .sorted(by: >)
            let kept = v.prefix(max(1, v.count - v.count / 3))
            // 算進來的每一個都要對得上一點（不能只靠一條很強的邊緣湊分數）
            guard (kept.last ?? 0) >= 0.35 else { return 0 }
            return kept.reduce(0, +) / Double(kept.count)
        }
        var best = 0.0, bestS = score(D, 0)               // 從放的位置往兩邊找：一樣好就選移動最少的
        var step = 1.0
        while step <= R {
            for d in [step, -step] where score(D, d) > bestS + 1e-9 { bestS = score(D, d); best = d }
            step += 1
        }
        var globalBest = 0.0
        for d in stride(from: -Rg, through: Rg, by: 1) { globalBest = max(globalBest, score(D, d, moveOnly: true)) }
        // 對得不夠好、照片到處都是邊緣、或只是巧合（比整段最好的對齊差很多）就不吸
        guard bestS >= max(0.6, 2 * meanD), bestS >= 0.85 * globalBest else { return nil }
        var fineS = score(G, best)                        // 細調：在 ±tol 內用沒放寬的邊緣找最準的位置
        for d in stride(from: best - Double(tol), through: best + Double(tol), by: 1) where score(G, d) > fineS + 1e-9 {
            fineS = score(G, d); best = d
        }
        var n = c
        let du = c.u * best
        switch grab {
        case .p0: n.p0 = n.p0 + du
        case .p1, .draw: n.p1 = n.p1 + du
        default: n.move(du)
        }
        return n
    }

    private func pick(_ s: CGPoint, _ g: ScanGeom, tol: CGFloat, stack: Bool, size: CGSize) -> Grab {
        let d = { (a: CGPoint) in hypot(a.x - s.x, a.y - s.y) }
        if d(g.p0) < tol { return .p0 }
        if d(g.p1) < tol { return .p1 }
        if g.bandHandles(stack: stack, size: size).contains(where: { d($0) < tol }) { return .band }
        let half = stack ? g.strip * size.height / 2 : 0.05 * size.height
        for (i, f) in baseTicks.enumerated() where f > 0 && f < 1 {        // 區域交界的刻度：拖它改區域
            let c = g.p0 + g.u * (Double(g.length) * f)
            if Self.segmentDistance(s, c + g.n * half, c + g.n * -half) < tol * 0.4 { return .tick(i) }
        }
        if Self.inside(s, g.band(stack: stack, size: size)) || Self.segmentDistance(s, g.p0, g.p1) < tol { return .move(s) }
        return .draw(s)
    }

    private func setTickCursor(_ on: Bool) {
        guard on != tickCursor else { return }
        tickCursor = on
        if on { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
    }

    /// 接近水平、垂直時自動對齊（2° 以內）；按住 ⇧ 每 15° 一格
    private func angleSnap(_ p: CGPoint, from a: CGPoint) -> CGPoint {
        let dx = p.x - a.x, dy = p.y - a.y, len = hypot(dx, dy)
        guard len > 0 else { return p }
        var ang = atan2(dy, dx)
        let shift = NSEvent.modifierFlags.contains(.shift)
        let step = shift ? Double.pi / 12 : Double.pi / 2
        let r = (ang / step).rounded() * step
        if shift || abs(ang - r) < 2 * .pi / 180 { ang = r }
        return CGPoint(x: a.x + len * cos(ang), y: a.y + len * sin(ang))
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .return, .escape:
            store.photoEditing = false
            return .handled
        default: break
        }
        guard var cur = g, let size = store.photoSize() else { return .ignored }
        if !store.isStackLayout, cur.curve == nil { cur.curve = cur.curveH(size) }
        let dirs: [KeyEquivalent: (CGFloat, CGFloat)] = [.leftArrow: (-1, 0), .rightArrow: (1, 0), .upArrow: (0, -1), .downArrow: (0, 1)]
        guard let (dx, dy) = dirs[press.key] else { return .ignored }
        if press.modifiers.contains(.option) {
            guard dy == 0 else { return .handled }
            cur.rotate(degrees: Double(dx) * 0.5)
        } else {
            let step = max(1, size.width / 800) * (press.modifiers.contains(.shift) ? 10 : 1)
            cur.move(CGVector(dx: dx * step, dy: dy * step))
        }
        g = cur
        store.setScan(cur)
        return .handled
    }

    static func inside(_ p: CGPoint, _ poly: [CGPoint]) -> Bool {
        guard poly.count >= 3 else { return false }
        var sign: CGFloat = 0
        for i in poly.indices {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            let c = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if c != 0 {
                if sign == 0 { sign = c } else if (c > 0) != (sign > 0) { return false }
            }
        }
        return true
    }

    static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
        guard l2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// 掃描線顏色：黃（預設）／白
struct ScanColorPicker: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let cur = store.currentChoice("scan_color") == "white" ? "white" : "yellow"
        HStack(spacing: 6) {
            ForEach([("yellow", T("黃線"), Color(hex: "#FFD400")), ("white", T("白線"), Color.white)], id: \.0) { id, name, c in
                Button { store.setOption("scan_color", .string(id)) } label: {
                    Circle().fill(c).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                        .padding(3)
                        .overlay(Circle().stroke(cur == id ? Theme.accent : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).help(name)
            }
        }
    }
}

/// 四個方向的小按鈕（也可以直接按方向鍵）
struct NudgePad: View {
    let action: (CGFloat, CGFloat) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach([("arrow.left", -1.0, 0.0), ("arrow.up", 0.0, -1.0), ("arrow.down", 0.0, 1.0), ("arrow.right", 1.0, 0.0)], id: \.0) { s, dx, dy in
                Button { action(dx, dy) } label: { Image(systemName: s).frame(width: 16, height: 14) }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
    }
}

// ── 成品圖上點照片條／照片：掃描線顏色、照片條放哪、方向鍵微調 ─────────────────
struct PhotoCard: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store
    @FocusState private var focused: Bool

    var body: some View {
        let stack = store.isStackLayout
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(hit.title).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            HStack {
                Text(T("掃描線"))
                Spacer(minLength: 12)
                ScanColorPicker()
            }
            if stack {
                HStack {
                    Text(T("放在"))
                    Spacer(minLength: 12)
                    Picker("", selection: Binding(get: { store.currentChoice("strip_pos") == "bottom" ? "bottom" : "top" },
                                                  set: { store.setOption("strip_pos", .string($0)) })) {
                        Text(T("上面")).tag("top"); Text(T("下面")).tag("bottom")
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            HStack {
                Text(stack ? T("移動照片") : T("移動線掃"))
                Spacer(minLength: 12)
                NudgePad { dx, dy in
                    store.nudgeScan(dx: dx, dy: dy, big: NSEvent.modifierFlags.contains(.shift))
                    focused = true
                }
            }
            Text(T("可以用方向鍵微調")).font(.caption).foregroundStyle(.secondary)
            Button { done(); store.photoEditing = true } label: {
                Label(stack ? T("重新選範圍…") : T("調整掃描線…"), systemImage: "crop")
            }
            .buttonStyle(.glass)
        }
        .padding(16)
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            let dirs: [KeyEquivalent: (CGFloat, CGFloat)] = [.leftArrow: (-1, 0), .rightArrow: (1, 0), .upArrow: (0, -1), .downArrow: (0, 1)]
            guard let (dx, dy) = dirs[press.key] else { return .ignored }
            store.nudgeScan(dx: dx, dy: dy, big: press.modifiers.contains(.shift))
            return .handled
        }
        .onAppear { focused = true }
    }
}
