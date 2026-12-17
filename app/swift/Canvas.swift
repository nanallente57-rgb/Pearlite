// Pearlite 2：中間的畫布。圖上點哪裡就在原地改哪裡（軸標題直接打字、刻度改範圍、圖例改位置…），
// 不跳出新視窗；提示也在視窗底部出現，幾秒後自己消失。
import AppKit
import SwiftUI

struct FigureCanvas<Accessory: View>: View {
    @EnvironmentObject var store: Store
    /// 版面上被浮動面板、抽屜蓋住的區域（圖和卡片都會避開）
    var insets = EdgeInsets()
    /// 浮動面板、底部抽屜：放在圖上面、點出來的卡片下面
    let accessory: Accessory

    init(insets: EdgeInsets = EdgeInsets(), @ViewBuilder accessory: () -> Accessory) {
        self.insets = insets
        self.accessory = accessory()
    }

    @State private var hover: Hit?
    @State private var editing: Hit?
    @State private var anchor: CGPoint = .zero      // 點下去的位置（畫布座標）
    @State private var card: CGRect = .zero         // 白色圖卡在畫布上的位置
    @State private var hudSize: CGSize = .zero
    @State private var copied = false
    @State private var boundDrag: BoundDrag?        // 正在拖的區域交界
    @State private var cursor: NSCursor?           // 現在換上的游標（交界＝左右箭頭、可以拖的字＝手）
    @State private var textDrag: TextDrag?          // 正在拖的文字（例如「This work」）
    @State private var rotDrag: RotDrag?            // 正在拖動旋轉的立體圖
    private let pad: CGFloat = 14                   // 白色圖卡的留白

    var body: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
                .contentShape(Rectangle())
                .onTapGesture { editing = nil }
            VStack(spacing: 10) {
                header
                if store.photoEditing && store.photoPath != nil && store.isMicrograph {
                    MicroEditor().padding(.top, 6)          // 照片＋比例尺：裁切、量比例尺
                } else if store.photoEditing && store.photoPath != nil {
                    PhotoScanEditor().padding(.top, 6)      // 照片放大，直接拖掃描線
                } else {
                    Spacer(minLength: 6)
                    if let img = store.preview { figure(img) } else { ProgressView().controlSize(.large) }
                    footer
                    Spacer(minLength: 6)
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 14)
            .padding(insets)
            accessory
        }
        .coordinateSpace(.named("canvas"))
        .overlay { GeometryReader { geo in hud(in: geo.size) } }
        .overlay(alignment: .bottom) { toast.padding(.bottom, insets.bottom + 18).padding(.trailing, insets.trailing) }
        .onChange(of: store.docSerial) { editing = nil; hover = nil }
        .onChange(of: store.photoEditing) { editing = nil; hover = nil }
        .onChange(of: store.hits) {
            if boundDrag?.done == true { boundDrag = nil }
            if textDrag?.done == true { textDrag = nil }
        }
        .onDisappear { setCursor(nil) }
        .onKeyPress(.escape) { guard editing != nil else { return .ignored }; editing = nil; return .handled }
        .animation(.snappy(duration: 0.22), value: editing?.id)
        .animation(.snappy(duration: 0.25), value: store.toast?.id)
    }

    // ── 標題：名字直接在這裡改 ───────────────────────────────────────────
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(T("未命名"), text: Binding(get: { store.doc?.name ?? "" }, set: { store.setName($0) }))
                .textFieldStyle(.plain)
                .font(Theme.titleFont(22))
                .frame(maxWidth: 460)
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
            if let back = store.backTo, back != store.docURL {
                // 從拼版打開這張圖來改：改完（存檔）按這裡回去，拼版會用新的樣子
                Button { store.open(back) } label: {
                    Label(T("回到拼版「\(back.pearliteName)」"), systemImage: "chevron.left")
                }
                .buttonStyle(.glass).controlSize(.small)
                .padding(.top, 4)
            }
            if let back = store.backToProject {
                Button { store.openProject(back) } label: {
                    Label(T("回到專案「\(back.pearliteName)」"), systemImage: "chevron.left")
                }
                .buttonStyle(.glass).controlSize(.small)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        guard let s = store.spec else { return "" }
        let status = L10n.tr(store.docURL == nil ? T("未儲存（⌘S 儲存）") : T("已儲存"))
        return (store.doc?.name ?? "").contains(s.name) ? status : s.name + " · " + status
    }

    // ── 圖卡：滑過會標出可以改的東西，點一下就改 ───────────────────────────
    private func figure(_ img: NSImage) -> some View {
        Image(nsImage: img)
            .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .padding(pad)
            .background(Color.white)
            .overlay { liveStrip.allowsHitTesting(false) }
            .overlay { highlights.allowsHitTesting(false) }
            .overlay(alignment: .top) {
                if let r = rotDrag {
                    let a = r.angles
                    Text(T("仰角 \(Int(a.elev.rounded()))°　方位角 \(Int(a.azim.rounded()))°"))
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.top, 10)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            #if UITEST
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { UITest.paper = $0.insetBy(dx: pad, dy: pad) }
            .onAppear {
                UITest.point = { id, open in                       // 滑到、點下圖上的某一個東西（nil＝收起來）
                    let h = store.hits.first { $0.id == id }
                    hover = open ? nil : h
                    editing = open ? h : nil
                    if let h { anchor = CGPoint(x: card.minX + pad + UITest.paper.width * h.rect[0], y: card.minY + pad + UITest.paper.height * (h.rect[1] + h.rect[3]) / 2) }
                }
            }
            #endif
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = locate(p)
                case .ended: hover = nil
                }
                updateCursor()
            }
            .onTapGesture { p in
                let h = locate(p)
                if h?.kind == "mark" {                          // 照片上的標註：直接打開標註畫面、選好它
                    store.selectedMark = h?.row; store.microMode = .marks; store.photoEditing = true
                    editing = nil; hover = nil
                    return
                }
                editing = h?.kind == "boundary" ? nil : h      // 交界是拿來拖的，點了不出卡片
                anchor = CGPoint(x: card.minX + p.x, y: card.minY + p.y)
                hover = nil
            }
            // 區域的交界（灰白交界、虛線）：左右拖動改區域，放開就寫回區域表
            // 可以拖的文字（「This work」）：拖到哪放到哪，放開就存位置
            .simultaneousGesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if let r = rotDrag {                      // 立體圖：左右拖＝轉方位角、上下拖＝改仰角
                        var r = r
                        r.now = v.location
                        rotDrag = r
                        let a = r.angles
                        store.rotatePreview(elev: a.elev, azim: a.azim)   // 一直畫快速預覽，畫面跟著手轉
                        return
                    }
                    if boundDrag == nil, textDrag == nil {
                        guard let h = locate(v.startLocation) else { return }
                        if let rot = h.rot, rot.count == 2 {
                            editing = nil; hover = nil
                            rotDrag = RotDrag(base: rot, start: v.startLocation, now: v.location)
                            updateCursor()
                            return
                        }
                        if h.kind == "boundary" {
                            editing = nil; hover = nil
                            boundDrag = BoundDrag(hit: h, x: v.location.x)
                        } else if h.drag != nil || h.kind == "scalebar" {
                            editing = nil; hover = nil
                            textDrag = TextDrag(hit: h, start: v.startLocation, now: v.location)
                        }
                        updateCursor()
                    } else if boundDrag?.done == false {
                        boundDrag?.x = v.location.x
                    } else if textDrag?.done == false {
                        textDrag?.now = v.location
                    }
                }
                .onEnded { _ in
                    if rotDrag != nil {
                        sendRotation(final: true)
                        rotDrag = nil
                        updateCursor()
                        return
                    }
                    if var t = textDrag, !t.done, t.hit.kind == "scalebar" {
                        // 比例尺：放在哪一半就換到那個角
                        let w = card.width - 2 * pad, h = card.height - 2 * pad, r = rect(t.hit)
                        let fx = (r.midX + t.now.x - t.start.x - pad) / max(w, 1), fy = (r.midY + t.now.y - t.start.y - pad) / max(h, 1)
                        let pos = (fy > 0.5 ? "lower" : "upper") + (fx > 0.5 ? " right" : " left")
                        if pos != store.currentChoice("sb_pos") {
                            store.setOption("sb_pos", .string(pos))
                            t.done = true; textDrag = t
                            Task { try? await Task.sleep(for: .seconds(3)); if textDrag?.done == true { textDrag = nil } }
                        } else {
                            textDrag = nil
                        }
                        updateCursor()
                        return
                    }
                    if var t = textDrag, !t.done {
                        if let key = t.hit.drag, let base = t.hit.base, base.count == 2, let fp = t.hit.figpt, fp.count == 2 {
                            let w = card.width - 2 * pad, h = card.height - 2 * pad
                            let dx = (t.now.x - t.start.x) / max(w, 1) * fp[0], dy = -(t.now.y - t.start.y) / max(h, 1) * fp[1]
                            store.setOption(key, .array([.number(((base[0] + dx) * 10).rounded() / 10),
                                                         .number(((base[1] + dy) * 10).rounded() / 10)]))
                            t.done = true; textDrag = t
                            Task { try? await Task.sleep(for: .seconds(3)); if textDrag?.done == true { textDrag = nil } }
                        } else {
                            textDrag = nil
                        }
                        updateCursor()
                        return
                    }
                    guard var b = boundDrag, !b.done else { return }
                    if let old = b.hit.value, let v = boundValue(b), abs(v - old) > 1e-9 {
                        store.moveBoundary(old, to: v, span: abs((b.hit.xmap?[3] ?? 1) - (b.hit.xmap?[1] ?? 0)))
                        b.done = true; boundDrag = b                   // 新的圖畫好之前，線先留在放開的位置
                        Task { try? await Task.sleep(for: .seconds(3)); if boundDrag?.done == true { boundDrag = nil } }
                    } else {
                        boundDrag = nil
                    }
                    updateCursor()
                })
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { f in
                if f.size != card.size { hover = nil }      // 換版面、縮放視窗：舊的標示框不要留著
                card = f
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
            .opacity(store.renderError == nil ? 1 : 0.35)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(store.sizeText).font(.callout).foregroundStyle(.secondary)
                if store.busy { ProgressView().controlSize(.mini) }
            }
            if !store.notes.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(store.notes, id: \.self) { Text($0).font(.callout.monospacedDigit()).textSelection(.enabled) }
                    }
                    // 複製：卡片右上角的小圖示，按了變成勾勾
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.notes.joined(separator: "\n"), forType: .string)
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.callout).frame(width: 18, height: 18)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.borderless).foregroundStyle(copied ? Theme.accent : Color.secondary)
                    .help(T("複製擬合結果"))
                }
                .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
            }
            if let err = store.renderError {
                VStack(alignment: .leading, spacing: 6) {
                    Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if let detail = store.renderDetail {
                        Button(T("複製錯誤訊息")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(detail, forType: .string)
                            store.message = T("已複製錯誤訊息")
                        }.buttonStyle(.tintLink)
                    }
                }
                .padding(10).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // ── 找出點到的是哪個東西 ─────────────────────────────────────────────
    private func locate(_ p: CGPoint) -> Hit? {
        let w = card.width - 2 * pad, h = card.height - 2 * pad
        guard w > 0, h > 0 else { return nil }
        let fx = (p.x - pad) / w, fy = (p.y - pad) / h
        if fx >= 0, fx <= 1, fy >= 0, fy <= 1, let hit = store.hits.last(where: { $0.contains(fx, fy) }) { return hit }
        return store.hits.first { $0.id == "figure" }      // 點到白邊＝整張圖
    }

    // ── 拖動旋轉立體圖 ─────────────────────────────────────────────
    struct RotDrag {
        let base: [Double]; let start: CGPoint; var now: CGPoint; var sent = Date.distantPast
        /// 和 matplotlib 自己的拖動一樣：往右拖方位角變小、往下拖仰角變大
        var angles: (elev: Double, azim: Double) {
            let e = min(90, max(-10, base[0] + Double(now.y - start.y) * 0.4))
            var a = base[1] - Double(now.x - start.x) * 0.5
            while a > 180 { a -= 360 }
            while a < -180 { a += 360 }
            return (e, a)
        }
    }

    /// 放開時寫入最後的角度（正式畫一張，點擊區域也跟著更新）
    private func sendRotation(final: Bool) {
        guard let r = rotDrag else { return }
        let a = r.angles
        store.endRotation(elev: a.elev, azim: a.azim)
    }

    // ── 拖區域交界 ─────────────────────────────────────────────────
    struct BoundDrag { let hit: Hit; var x: CGFloat; var done = false }

    /// 拖到的位置換成 X 值（不能越過隔壁的交界、不能出 X 軸範圍）
    private func boundValue(_ b: BoundDrag) -> Double? {
        guard let m = b.hit.xmap, m.count == 4, m[2] != m[0], let old = b.hit.value else { return nil }
        let w = card.width - 2 * pad
        guard w > 0 else { return nil }
        let v = m[1] + ((b.x - pad) / w - m[0]) / (m[2] - m[0]) * (m[3] - m[1])
        let others = store.hits.filter { $0.kind == "boundary" && $0.id != b.hit.id }.compactMap(\.value)
        let eps = abs(m[3] - m[1]) * 0.005
        let lo = (others.filter { $0 < old }.max() ?? min(m[1], m[3])) + eps
        let hi = (others.filter { $0 > old }.min() ?? max(m[1], m[3])) - eps
        return min(max(v, lo), hi)
    }

    /// X 值在圖卡上的橫向位置
    private func boundX(_ v: Double, _ m: [Double]) -> CGFloat {
        pad + (m[0] + (v - m[1]) / (m[3] - m[1]) * (m[2] - m[0])) * (card.width - 2 * pad)
    }

    struct TextDrag { let hit: Hit; let start: CGPoint; var now: CGPoint; var done = false }

    /// 交界上＝左右箭頭；可以拖的字上＝張開的手，拖的時候握起來
    private func updateCursor() {
        if boundDrag != nil || hover?.kind == "boundary" { setCursor(.resizeLeftRight) }
        else if rotDrag != nil { setCursor(.closedHand) }
        else if let t = textDrag, !t.done { setCursor(.closedHand) }
        else if hover?.drag != nil || hover?.kind == "scalebar" || hover?.rot != nil { setCursor(.openHand) }
        else { setCursor(nil) }
    }

    private func setCursor(_ c: NSCursor?) {
        guard c !== cursor else { return }
        if cursor != nil { NSCursor.pop() }
        c?.push()
        cursor = c
    }

    /// 拖文字時：框跟著手走
    @ViewBuilder private var textOverlay: some View {
        if let t = textDrag {
            let r = rect(t.hit).offsetBy(dx: t.now.x - t.start.x, dy: t.now.y - t.start.y)
            box(r, strong: true)
        }
    }

    /// 方向鍵微調照片條：新圖還沒畫好之前，直接用照片照目前的掃描線畫在照片條的位置（不等引擎）
    @ViewBuilder private var liveStrip: some View {
        if store.liveStrip, store.isStackLayout, let h = store.hits.first(where: { $0.id == "photo" }),
           let m = h.strip, m.count == 4, m[3] > m[2], m[1] > m[0],
           let g = store.scanGeom(), let size = store.photoSize(), let img = store.photoImage() {
            let r = rect(h), color = store.scanColor
            Canvas { ctx, _ in
                let u = g.u, n = g.n, L = Double(g.length)
                let s = L / (m[3] - m[2])                          // 每單位幾個像素
                let a = (m[0] - m[2]) * s, b = (m[1] - m[2]) * s   // 照片條左右兩端在掃描線上的位置
                let hs = g.strip * size.height
                guard b > a, hs > 0 else { return }
                let sx = r.width / (b - a), sy = r.height / hs
                ctx.clip(to: Path(r))
                ctx.fill(Path(r), with: .color(.white))
                var c = ctx
                c.concatenate(CGAffineTransform(a: u.dx * sx, b: -n.dx * sy, c: u.dy * sx, d: -n.dy * sy,
                                                tx: r.minX + (-(u.dx * g.p0.x + u.dy * g.p0.y) - a) * sx,
                                                ty: r.minY + (hs / 2 + (n.dx * g.p0.x + n.dy * g.p0.y)) * sy))
                c.draw(Image(nsImage: img), in: CGRect(origin: .zero, size: size))
                var line = Path()
                line.move(to: CGPoint(x: r.minX - a * sx, y: r.midY))
                line.addLine(to: CGPoint(x: r.minX + (L - a) * sx, y: r.midY))
                ctx.stroke(line, with: .color(color), lineWidth: 1)
            }
        }
    }

    @ViewBuilder private var boundOverlay: some View {
        if let b = boundDrag, let m = b.hit.xmap, m.count == 4, let v = boundValue(b) {
            let r = rect(b.hit), x = boundX(v, m)
            Rectangle().fill(Theme.accent).frame(width: 2, height: max(r.height, 1))
                .offset(x: x - 1, y: r.minY)
            Text(Store.roundForAxis(v, span: abs(m[3] - m[1])))
                .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Theme.accent, in: Capsule())
                .fixedSize()
                .offset(x: x - 18, y: max(r.minY - 20, 2))
        }
    }

    /// 點到的東西重畫後的樣子（例如照片條從上面搬到下面）：選取框、卡片跟著走
    private func current(_ e: Hit) -> Hit { store.hits.first { $0.id == e.id } ?? e }

    /// Hit 在圖卡上的位置
    private func rect(_ h: Hit) -> CGRect {
        if h.id == "figure" { return CGRect(origin: .zero, size: card.size).insetBy(dx: 2, dy: 2) }
        let w = card.width - 2 * pad, hh = card.height - 2 * pad
        guard h.rect.count == 4 else { return .zero }
        return CGRect(x: pad + h.rect[0] * w, y: pad + h.rect[1] * hh,
                      width: (h.rect[2] - h.rect[0]) * w, height: (h.rect[3] - h.rect[1]) * hh)
    }

    private var highlights: some View {
        ZStack(alignment: .topLeading) {
            // 重畫後那個東西不見了（例如關掉擬合，方程式消失）就不畫選取框
            if let e = editing, e.id == "figure" || store.hits.contains(where: { $0.id == e.id }) { box(rect(current(e)), strong: true) }
            boundOverlay
            textOverlay
            if let h = hover, h.id != editing?.id, boundDrag == nil, textDrag == nil {
                box(rect(h), strong: false)
                let r = rect(h)
                Text(h.title)
                    .font(.caption2.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.accent, in: Capsule())
                    .fixedSize()
                    .offset(x: max(r.minX, 2), y: r.minY >= 18 ? r.minY - 17 : r.maxY + 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func box(_ r: CGRect, strong: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Theme.accent.opacity(strong ? 0.10 : 0.06))
            .stroke(Theme.accent.opacity(strong ? 0.9 : 0.55), lineWidth: strong ? 1.5 : 1)
            .frame(width: max(r.width, 1), height: max(r.height, 1))
            .offset(x: r.minX, y: r.minY)
    }

    // ── 點了之後：原地出現的玻璃小卡 ────────────────────────────────────
    @ViewBuilder private func hud(in size: CGSize) -> some View {
        if let e = editing, store.doc != nil {
            Group {
                if e.kind == "text", let key = e.keys.first {
                    InlineText(title: e.title, text: store.optionText(key), done: { editing = nil },
                               reset: e.drag.flatMap { k in
                                   store.doc?.options[k].map { $0 != .null } == true ? { store.setOption(k, .null) } : nil
                               })
                } else if e.kind == "cell" {
                    InlineText(title: e.title, text: store.cellText(e)) { editing = nil }
                } else if e.kind == "sub" {
                    SubfigCard(hit: e) { editing = nil }
                } else if e.kind == "photo" && store.isMicrograph {
                    MicroCard(hit: e) { editing = nil }
                } else if e.kind == "scalebar" {
                    ScaleBarCard(hit: e) { editing = nil }
                } else if e.kind == "photo" {
                    PhotoCard(hit: e) { editing = nil }
                } else if e.kind == "region" {
                    RegionCard(hit: e) { editing = nil }
                } else {
                    HitPanel(hit: e) { editing = nil }
                }
            }
            .id(e.id)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { hudSize = $0 }
            .position(place(e, in: size))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func place(_ e: Hit, in size: CGSize) -> CGPoint {
        let w = max(hudSize.width, 1), h = max(hudSize.height, 1)
        // 可以放卡片的範圍：避開浮動面板、抽屜；放不下時才允許疊在它們上面
        let left = insets.leading + 12, top = insets.top + 12
        var right = size.width - insets.trailing - 12, bottom = size.height - insets.bottom - 12
        if w > right - left { right = size.width - 12 }
        if h > bottom - top { bottom = size.height - 12 }
        let clamp = { (p: CGPoint) -> CGPoint in
            CGPoint(x: min(max(p.x, left + w / 2), right - w / 2), y: min(max(p.y, top + h / 2), bottom - h / 2))
        }
        let fits = { (p: CGPoint) -> Bool in
            p.x - w / 2 >= left && p.x + w / 2 <= right && p.y - h / 2 >= top && p.y + h / 2 <= bottom
        }
        if e.kind == "photo" || e.kind == "scalebar" {          // 照片、照片條、比例尺：先試整張圖外面（下、右、左、上），不擋住要看的東西
            let tries = [CGPoint(x: card.midX, y: card.maxY + 12 + h / 2), CGPoint(x: card.maxX + 12 + w / 2, y: card.minY + h / 2),
                         CGPoint(x: card.minX - 12 - w / 2, y: card.minY + h / 2), CGPoint(x: card.midX, y: card.minY - 12 - h / 2)]
            if let c = tries.first(where: fits) { return c }
        }
        let r = rect(current(e)).offsetBy(dx: card.minX, dy: card.minY)
        let big = r.width * r.height > card.width * card.height * 0.3
        var c: CGPoint
        if ((e.kind == "panel" || e.kind == "photo" || e.kind == "region") && big) || e.kind == "sub" {      // 繪圖區、整張圖、拼版的一格：放在點的位置旁邊
            c = CGPoint(x: anchor.x + 18 + w / 2, y: anchor.y - 24 + h / 2)
            if c.x + w / 2 > right { c.x = anchor.x - 18 - w / 2 }
        } else if ["panel", "photo", "region", "scalebar"].contains(e.kind) {   // 刻度、圖例、照片條、區域、比例尺：貼在旁邊
            let tries = [CGPoint(x: r.maxX + 12 + w / 2, y: r.minY + h / 2),
                         CGPoint(x: r.minX - 12 - w / 2, y: r.minY + h / 2),
                         CGPoint(x: r.midX, y: r.maxY + 10 + h / 2),
                         CGPoint(x: r.midX, y: r.minY - 10 - h / 2)]
            // 先找完全放得下的；都放不下就夾進畫面後、挑第一個不會蓋住它的
            c = tries.first(where: fits)
                ?? tries.map(clamp).first { !CGRect(x: $0.x - w / 2, y: $0.y - h / 2, width: w, height: h).intersects(r) }
                ?? tries[0]
        } else if r.height > r.width * 1.5 {                    // 直的字（y 軸標題）：放右邊
            c = CGPoint(x: r.maxX + 10 + w / 2, y: r.midY)
        } else {                                                // 橫的字：放下面，放不下就放上面
            c = CGPoint(x: r.midX, y: r.maxY + 8 + h / 2)
            if c.y + h / 2 > bottom { c.y = r.minY - 8 - h / 2 }
        }
        return clamp(c)
    }

    // ── 底部提示 ─────────────────────────────────────────────────────
    @ViewBuilder private var toast: some View {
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

extension FigureCanvas where Accessory == EmptyView {
    init(insets: EdgeInsets = EdgeInsets()) { self.init(insets: insets) { EmptyView() } }
}

// ── 直接打字的玻璃小條（軸標題、圖上的文字、雷達圖維度名稱）────────────────
struct InlineText: View {
    let title: String
    @Binding var text: String
    let done: () -> Void
    var reset: (() -> Void)? = nil      // 可以拖的文字：回到預設位置

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                RichField(text: $text, placeholder: title, fontSize: 14, autoFocus: true, commit: done)
                    .padding(.top, 3)
                Button(action: done) { Image(systemName: "checkmark").fontWeight(.semibold) }
                    .buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.small)
                    .help(T("完成 ↩"))
            }
            HStack(spacing: 6) {
                FormatBar()
                Spacer(minLength: 4)
                if let reset {
                    Button { reset() } label: { Label(T("回到預設位置"), systemImage: "arrow.uturn.backward").font(.caption) }
                        .buttonStyle(.borderless).help(T("拖過的位置不要了，放回點旁邊"))
                } else {
                    Text(FormatBar.hint).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 8)
        .frame(width: 340)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

// ── 點了刻度、圖例、繪圖區、白邊後出現的玻璃設定卡 ─────────────────────────
struct HitPanel: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store

    private var opts: [OptionSpec] {
        store.visibleOptions(hit.keys.compactMap { k in store.spec?.options.first { $0.key == k } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(hit.title).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            if hit.data == true && store.hasErrorBars { ErrorBarControl(inForm: false) }
            ForEach(opts) { OptionControl(opt: $0) }
            if hit.data == true {
                Button { store.revealData(); done() } label: { Label(T("編輯數據"), systemImage: "tablecells") }
                    .buttonStyle(.glass)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 330)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

// ── 點了拼版的某一格：換成別張圖、打開來改 ─────────────────────────────
struct SubfigCard: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store
    @State private var pane: SlotPane?
    @State private var library = false

    var body: some View {
        let key = store.spec?.figures ?? "panels"
        let refs = FigureList.refs(store.table(key))
        let row = hit.row ?? 0
        let cur = row < refs.count ? refs[row] : ""
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(hit.title).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(T("放哪張圖"))
                FigureSlot(tableKey: key, row: row, pane: Binding(get: { pane }, set: { v in withAnimation(.snappy(duration: 0.22)) { pane = v } }),
                           library: $library)
                if let p = pane {
                    SlotPanel(tableKey: key, row: row, pane: Binding(get: { pane }, set: { v in withAnimation(.snappy(duration: 0.22)) { pane = v } }),
                              library: $library, kind: p)
                }
            }
            if store.refTemplate(cur) == "photo" && !cur.hasPrefix("filec:") {
                zoomRow(refs: refs, row: row, cur: cur)
            }
            if store.url(forRef: cur) != nil {
                Button { done(); store.openFigure(cur) } label: { Label(T("打開這張圖來改"), systemImage: "arrow.up.forward.square") }
                    .buttonStyle(.glass)
            } else if Store.isLocalImage(cur) {
                Text(T("直接放入的圖片，不含比例尺和標註。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(T("這一格目前顯示範例。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 330)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

extension SubfigCard {
    /// 這一格是別格照片裡哪個框的放大：框上自動寫這一格的標號，相鄰時畫虛線連過來
    @ViewBuilder func zoomRow(refs: [String], row: Int, cur: String) -> some View {
        let zooms: [[String: JSONValue]] = {
            if case .array(let a)? = store.doc?.options["zooms"] { return a.compactMap { if case .object(let o) = $0 { o } else { nil } } }
            return []
        }()
        let mine = zooms.first { $0["to"]?.string == cur }
        let curTag: String = {
            guard let m = mine, let f = m["from"]?.string, let j = refs.firstIndex(of: f) else { return "" }
            return "\(j):\(Int(m["box"]?.number ?? 0))"
        }()
        let options: [(String, String)] = refs.indices.filter { $0 != row }.flatMap { j in
            store.boxes(in: refs[j]).enumerated().map { (bi, name) in ("\(j):\(bi)", T("\(FigureList.letter(j)) 的\(name)")) }
        }
        // 自動找位置：別格是圖庫裡的照片（能加框），這一格也是照片
        let canFind = store.photoPath(ofRef: cur) != nil
        let finds: [(String, String)] = canFind ? refs.indices.filter { j in
            j != row && !Store.isLocalImage(refs[j]) && Store.kind(ofTemplate: store.refTemplate(refs[j])) == "photo"
        }.map { j in ("find:\(j)", T("在 \(FigureList.letter(j)) 裡自動找位置（新增框）")) } : []
        HStack {
            Text(T("放大自")).fixedSize()
            Spacer(minLength: 12)
            Picker("", selection: Binding(get: { curTag }, set: { v in
                if v.hasPrefix("find:"), let j = Int(v.dropFirst(5)), refs.indices.contains(j) {
                    let from = refs[j]
                    Task {
                        if let bi = await store.locateZoom(from: from, to: cur) {
                            var z = zooms.filter { $0["to"]?.string != cur }
                            z.append(["from": .string(from), "box": .number(Double(bi)), "to": .string(cur)])
                            store.setOption("zooms", .array(z.map { .object($0) }))
                            store.message = T("已在 \(FigureList.letter(j)) 框出這一格拍的範圍")
                        } else {
                            store.message = T("在 \(FigureList.letter(j)) 裡找不到這一格拍的地方（可能不是同一個位置）")
                        }
                    }
                    return
                }
                var z = zooms.filter { $0["to"]?.string != cur }
                let parts = v.split(separator: ":")
                if parts.count == 2, let j = Int(parts[0]), let bi = Int(parts[1]), refs.indices.contains(j) {
                    z.append(["from": .string(refs[j]), "box": .number(Double(bi)), "to": .string(cur)])
                }
                store.setOption("zooms", z.isEmpty ? .null : .array(z.map { .object($0) }))
            })) {
                Text(T("不是放大圖")).tag("")
                if !options.isEmpty { Divider() }
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
                if !finds.isEmpty { Divider() }
                ForEach(finds, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden().fixedSize()
            .disabled(options.isEmpty && finds.isEmpty)
        }
        .help(options.isEmpty ? T("別格的照片裡還沒有框：選「自動找位置」，或在那張照片「標註…」用「框」圈出放大的範圍")
                              : T("選了以後，那個框會自動寫上這一格的標號；兩格相鄰時用虛線連過來（「版面」可以關）。框上直接寫這一格的標號（例如 b）也會自動連上"))
    }
}

// ── 點了圖上的區域名稱：改名稱、範圍，或刪掉這一區 ─────────────────────────
struct RegionCard: View {
    let hit: Hit
    let done: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        let key = hit.table ?? "regions", r = hit.row ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(T("區域")).font(.headline)
                Spacer(minLength: 16)
                Button(action: done) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(T("關閉"))
            }
            HStack {
                Text(T("名稱"))
                Spacer(minLength: 12)
                RichBox(text: store.cell(key, r, "label"), cell: true, formats: "sub").frame(width: 170)
            }
            HStack(spacing: 5) {
                Text(T("範圍"))
                Spacer(minLength: 12)
                number(store.cell(key, r, "x0"))
                Text("–").foregroundStyle(.secondary)
                number(store.cell(key, r, "x1"))
            }
            HStack {
                Button(role: .destructive) { done(); store.removeRow(key, r) } label: { Label(T("刪除這一區"), systemImage: "trash") }
                    .buttonStyle(.borderless)
                Spacer()
                Toggle(T("交界虛線"), isOn: Binding(get: { store.doc?.options["boundaries"]?.bool ?? true },
                                              set: { store.setOption("boundaries", .bool($0)) }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            Text(T("要重新分區，可以在「區域」按「自動判斷」")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 330)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private func number(_ b: Binding<String>) -> some View {
        AccentField(text: b, align: .right, width: 64, number: true)
    }
}

/// 設定卡裡的一個項目（不在 Form 裡，所以自己排版）
struct OptionControl: View {
    let opt: OptionSpec
    @EnvironmentObject var store: Store
    private var value: JSONValue { store.doc?.options[opt.key] ?? .null }

    var body: some View {
        switch opt.kind {
        case "text":
            VStack(alignment: .leading, spacing: 4) {
                Text(opt.title).font(.callout).foregroundStyle(.secondary)
                RichBox(text: store.optionText(opt.key))
            }
        case "number":
            HStack {
                Text(opt.title)
                Spacer(minLength: 12)
                NumberField(value: value.number, prompt: opt.placeholder ?? "") { store.setOption(opt.key, $0.map { .number($0) } ?? .null) }
            }.help(opt.help ?? "")
        case "toggle":
            HStack {
                Text(opt.title)
                Spacer(minLength: 12)
                Toggle("", isOn: Binding(get: { value.bool ?? false }, set: { store.setOption(opt.key, .bool($0)) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        case "choice":
            let picker = Picker("", selection: Binding(get: { value.string ?? opt.choices?.first?.first ?? "" }, set: { store.setOption(opt.key, .string($0)) })) {
                ForEach(opt.choices ?? [], id: \.self) { c in Text(c.count > 1 ? c[1] : c[0]).tag(c[0]) }
            }.labelsHidden()
            // 一律標題在左、選單靠右同一行（和開關、數字一樣）；選項文字很長（曲線類型附公式）時選單限寬，放不下的字截掉
            let long = (opt.choices ?? []).contains(where: { ($0.last ?? "").count > 12 })
            HStack {
                Text(opt.title).fixedSize()
                Spacer(minLength: 12)
                if long { picker.frame(maxWidth: 190) } else { picker.fixedSize() }
            }
        case "range":
            HStack {
                Text(opt.title).fixedSize()
                Spacer(minLength: 12)
                RangeFields(value: value.range) { r in
                    store.setOption(opt.key, r.map { .array([.number($0.0), .number($0.1)]) } ?? .null)
                }
            }
        case "palette":
            VStack(alignment: .leading, spacing: 6) {
                Text(opt.title).font(.callout).foregroundStyle(.secondary)
                PaletteGrid(selected: value.string ?? "okabe") { store.setOption(opt.key, .string($0)) }
            }
        case "mosaic":
            VStack(alignment: .leading, spacing: 6) {
                Text(opt.title).font(.callout).foregroundStyle(.secondary)
                MosaicPicker(opt: opt)
            }
        case "chips":                                   // 一排可以各自開關的按鈕（對數刻度 X／Y、曲面的顯示項目）
            ChipToggles(title: opt.title, items: opt.choices ?? [], sep: opt.sep)
        case "cmap":
            CmapGrid(opt: opt)
        case "colormode":
            ColorModeRow(opt: opt)
        case "sbstyle":
            VStack(alignment: .leading, spacing: 6) {
                Text(opt.title)
                ScaleBarStylePicker()
            }
        default:
            EmptyView()
        }
    }
}

/// 配色：全部色票直接排出來，點一下就換（不開新視窗）
struct PaletteGrid: View {
    let selected: String
    let commit: (String) -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(store.palettes) { p in
                    let on = p.id == selected
                    Button { commit(p.id) } label: {
                        Swatches(colors: p.colors)
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(on ? Theme.selectFill : .clear))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(on ? Theme.accent : .clear, lineWidth: Theme.selectLine))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(p.name)
                }
            }
            Text(store.palettes.first { $0.id == selected }?.name ?? "").font(.caption).foregroundStyle(.secondary)
        }
    }
}
